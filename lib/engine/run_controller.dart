// The one running timer, owned by the app rather than by a screen, so it
// keeps going without one: started from the home-screen widget, or with
// the app closed. The timer screen shows and controls it.
//
// It ticks the run, plays each phase change's sound and vibration, and keeps
// the background service's notification, the widget and the Discord status
// up to date.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../app/settings.dart';
import '../models/preset.dart';
import '../models/macro.dart';
import '../platform/alerts.dart';
import '../platform/app_blocker.dart';
import '../platform/curbox.dart';
import '../platform/discord.dart';
import '../platform/macros.dart';
import '../platform/window.dart';
import '../util/format.dart';
import 'timer_run.dart';

/// "Focus", or "Random phase" when unnamed, or "Done".
String phaseTitle(TimerRun run) {
  if (run.finished) return 'Done';
  final c = run.current;
  if (c == null) return '';
  return phaseName(run.preset.phases[c.index]);
}

/// A phase's label, or "Random phase" when it has none.
String phaseName(Phase phase) => phase.label.isNotEmpty
    ? phase.label
    : '${phaseKindLabel(phase.kind)} phase';

/// The indexes of the (up to [count]) phases after the current one,
/// wrapping round for a repeating timer or group.
List<int> upcomingPhases(TimerRun run, {int count = 3}) => run.upcoming(count);

/// The group the phase is in (the innermost one), or null at the
/// timer's top level.
String? groupText(TimerRun run) {
  final levels = run.position.levels;
  return levels.length > 1 ? levels.last.label : null;
}

/// "Phase 2 of 3": where the phase is in its group, or in the timer at
/// the top level. A group inside counts as one.
String phaseCountText(TimerRun run) =>
    'Phase ${run.position.phaseNumber} of ${run.position.phaseTotal}';

/// The current group's round, or the timer's at the top level: "Round 2
/// of 4", "Round 3" when endless. Null when it runs once.
String? roundText(TimerRun run) => switch (run.position.rounds) {
  1 => null,
  0 => 'Round ${run.position.round}',
  final n => 'Round ${run.position.round} of $n',
};

/// The phase with its group: "Pomodoro · Action", or just "Action".
String phaseWithGroup(TimerRun run) =>
    [?groupText(run), phaseTitle(run)].join(' · ');

/// A new phase's notification text: how long it lasts, the counters and
/// what comes next. "4m 12s · Phase 2 of 3 · Round 2\nNext: Rest".
String phaseNotice(TimerRun run) {
  final c = run.current;
  if (c == null) return '';
  final next = upcomingPhases(run, count: 1);
  final facts = [
    formatHms(c.seconds),
    ?groupText(run),
    phaseCountText(run),
    ?roundText(run),
  ].join(' · ');
  final after = next.isEmpty
      ? 'Last phase'
      : 'Next: ${phaseName(run.preset.phases[next.first])}';
  return '$facts\n$after';
}

class RunController extends ChangeNotifier with WidgetsBindingObserver {
  RunController(this.settings, {DiscordPresence? discord})
    : discord = discord ?? DiscordPresence() {
    WidgetsBinding.instance.addObserver(this);
    settings.addListener(_updateDiscord);
    _updateDiscord();
  }

  final AppSettings settings;

  /// The Discord status, when [AppSettings.discordStatus] is on.
  final DiscordPresence discord;
  bool _discordOn = false;

  /// The current run: running, paused or finished. Null when stopped.
  TimerRun? get run => _run;
  TimerRun? _run;
  Timer? _ticker;

  /// Whether the app is on screen (no phase pop-ups then). Without a
  /// screen (started from the widget) the lifecycle is never "resumed".
  bool _visible =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// When the notification was last updated, to move its progress bar
  /// every few seconds.
  DateTime _lastSync = DateTime.now();

  /// Starts [preset] from its first phase, replacing any run.
  void start(Preset preset) {
    // Replacing a running timer ends its phase.
    if (_run case final old? when !old.finished) {
      _macros(ended: old.current?.index);
    }
    _run = TimerRun(preset)..start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => tick());
    // With "Start of phase", the first phase gets its sound too.
    _alert(starting: true);
    _macros(started: true);
    _sync();
    notifyListeners();
  }

  /// Runs the current timer again from the start (after it finished).
  void restart() {
    if (_run case final r?) start(r.preset);
  }

  void stop() {
    final r = _run;
    if (r == null) return;
    // Stopping ends the current phase, for macros that tidy up.
    if (!r.finished) _macros(ended: r.current?.index);
    _ticker?.cancel();
    _ticker = null;
    _run = null;
    _sync();
    notifyListeners();
  }

  void togglePause() {
    final r = _run;
    if (r == null || r.finished) return;
    if (r.paused) {
      r.resume();
      // The phase now ends later: move Curbox sessions' end with it.
      if (r.current case final c?) {
        for (final m in _macrosOf(r.preset.phases[c.index].startMacros)) {
          if (m.kind == MacroKind.curbox &&
              m.curboxAction == CurboxAction.focus) {
            _startCurbox(m, phaseTitle(r), resumed: true);
          }
        }
      }
    } else {
      r.pause();
    }
    _sync();
    notifyListeners();
  }

  void skip() {
    final r = _run;
    if (r == null || r.finished) return;
    r.skip();
    _alert(); // the skipped phase's sound, as if it had ended
    _macros(ended: r.lastEndedIndex, started: true);
    if (r.finished) _ticker?.cancel();
    _sync(newPhase: true);
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    if (_visible) tick(quiet: true);
  }

  /// Moves the run on; called every 200 ms while it runs.
  @visibleForTesting
  void tick({bool quiet = false}) {
    final r = _run;
    if (r == null) return;
    final done = r.tick();
    if (done > 0) {
      if (!quiet) _alert();
      // Unlike sounds, macros still fire late: they change things.
      _macros(ended: r.lastEndedIndex, started: true);
      _sync(newPhase: true);
    } else if (!r.paused &&
        !r.finished &&
        DateTime.now().difference(_lastSync) > const Duration(seconds: 5) &&
        settings.notifications == NotificationMode.progress) {
      _sync(); // move the progress bar
    }
    if (r.finished) _ticker?.cancel();
    notifyListeners();
  }

  /// Sound and vibration for a phase change, each at the moment chosen in
  /// Settings. The sound belongs to the phase that just ended, or to the
  /// one that just started; with "Phase start", the end of a run-once timer
  /// plays the default sound. [starting] is the very start of a run, which
  /// only alerts for "Phase start".
  Future<void> _alert({bool starting = false}) async {
    final r = _run;
    if (r == null) return;
    final s = settings;
    bool fires(AlertTiming t) =>
        t != AlertTiming.off && (!starting || t == AlertTiming.start);
    // The phase whose own choice applies: the one starting, or the one
    // that just ended. None at the end of a run in start mode → default.
    Phase? phaseFor(AlertTiming t) {
      final i = t == AlertTiming.start
          ? (r.finished ? null : r.current?.index)
          : r.lastEndedIndex;
      return i == null ? null : r.preset.phases[i];
    }

    if (fires(s.vibrateTiming)) {
      vibrate(s.vibrationFor(phaseFor(s.vibrateTiming)?.vibration));
    }
    if (fires(s.soundTiming)) {
      await playSound(s.soundFor(phaseFor(s.soundTiming)?.sound));
    }
  }

  /// The macros with these ids that still exist and run on this device.
  List<Macro> _macrosOf(List<String> ids) => [
    for (final id in ids)
      if (settings.macroById(id) case final m? when macroKindRuns(m.kind)) m,
  ];

  /// Fires the macros of a phase change: those of the phase that [ended]
  /// (its index), and when [started], those of the phase now current.
  ///
  /// A Curbox macro fired at a phase's start lasts for the phase: focus
  /// stops and switches are put back when it ends. Fired at the end it is
  /// a one-off change that stays.
  void _macros({int? ended, bool started = false}) {
    final r = _run;
    if (r == null || !macrosSupported) return;
    final phases = r.preset.phases;
    final c = r.current;
    final upcoming = upcomingPhases(r, count: 1);
    String nameAt(int i) => phaseName(phases[i]);
    if (ended != null) {
      final phase = nameAt(ended);
      for (final m in _macrosOf(phases[ended].startMacros)) {
        if (m.kind != MacroKind.curbox) continue;
        m.curboxAction.isSwitch
            ? _restoreSwitch(m, phase)
            : _stopCurbox(m, phase);
      }
      for (final m in _macrosOf(phases[ended].endMacros)) {
        if (m.kind != MacroKind.curbox) {
          _fire(
            MacroEvent(
              macro: m,
              event: 'end',
              phase: phase,
              timer: r.preset.name,
              // After a stop or the last phase there is no next one.
              next: started && !r.finished && c != null ? nameAt(c.index) : '',
              phaseNumber: ended + 1,
              round: r.round,
            ),
          );
        } else if (m.curboxAction.isSwitch) {
          _setSwitch(m, phase, lasting: true);
        }
        // A focus session needs a phase to last for: start only.
      }
    }
    if (started && c != null && !r.finished) {
      final phase = nameAt(c.index);
      for (final m in _macrosOf(phases[c.index].startMacros)) {
        if (m.kind != MacroKind.curbox) {
          _fire(
            MacroEvent(
              macro: m,
              event: 'start',
              phase: phase,
              timer: r.preset.name,
              next: upcoming.isEmpty ? '' : nameAt(upcoming.first),
              phaseNumber: c.index + 1,
              round: r.round,
              seconds: c.seconds,
            ),
          );
        } else if (m.curboxAction.isSwitch) {
          _setSwitch(m, phase);
        } else {
          _startCurbox(m, phase);
        }
      }
    }
  }

  /// Adds a call to the macro log in Settings → Macros.
  void _log(Macro m, String phase, String what, String answer) =>
      settings.logMacro(
        MacroLogEntry(
          at: DateTime.now(),
          macro: m.displayName,
          what: what,
          answer: answer,
          phase: phase,
          timer: _run?.preset.name ?? '',
        ),
      );

  void _fire(MacroEvent e) {
    final macro = e.macro;
    final timer = e.timer;
    fireMacro(e).then((answer) {
      settings.logMacro(
        MacroLogEntry(
          at: DateTime.now(),
          macro: macro.displayName,
          what: macro.kind == MacroKind.command
              ? 'Command at phase ${e.event}'
              : 'Broadcast "${macro.macroName}" at phase ${e.event}',
          answer: answer,
          phase: e.phase,
          timer: timer,
        ),
      );
    });
  }

  /// Curbox focus with [m]'s group until the current phase ends.
  void _startCurbox(Macro m, String phase, {bool resumed = false}) {
    final r = _run;
    if (r == null || m.curboxGroup.isEmpty) return;
    final ends = DateTime.now().add(r.remaining);
    startCurboxFocus(m.curboxGroup, ends).then((answer) {
      _log(
        m,
        phase,
        '${resumed ? 'Resumed: focus' : 'Focus'} on with '
        '${m.curboxGroupName} until ${clockTime(ends)}',
        answer,
      );
    });
  }

  void _stopCurbox(Macro m, String phase) {
    stopCurboxFocus(m.curboxGroup).then((answer) {
      _log(
        m,
        phase,
        answer == 'SKIPPED'
            ? 'Focus off: no ${m.curboxGroupName} session was on'
            : 'Focus off',
        answer,
      );
    });
  }

  /// Curbox switch calls run one after another, so a phase's "put it
  /// back" always lands before the next phase's "set it".
  Future<void> _switchQueue = Future.value();

  /// Each switch set by a running phase (by macro id), with its state
  /// before: put back when the phase ends. Null when Curbox didn't say.
  final _switchWas = <String, ({bool? was})>{};

  void _queueSwitch(Future<void> Function() call) {
    _switchQueue = _switchQueue.then((_) => call()).catchError((Object e) {
      debugPrint('Curbox switch failed: $e');
    });
  }

  /// Sets [m]'s Curbox switch for the phase, remembering its state to
  /// put back at its end; when [lasting], it stays as set.
  void _setSwitch(Macro m, String phase, {bool lasting = false}) =>
      _queueSwitch(() async {
        final r = await setCurboxSwitch(
          m.curboxAction,
          target: m.curboxGroup,
          enable: m.curboxEnable,
        );
        final was = r.was == null ? '' : ' (was ${r.was! ? 'on' : 'off'})';
        _log(m, phase, '${m.curboxSwitchName(m.curboxEnable)}$was', r.answer);
        if (r.answer == 'OK' && !lasting) {
          _switchWas.putIfAbsent(m.id, () => (was: r.was));
        }
      });

  /// Puts [m]'s switch back as it was before its phase: the other way
  /// when Curbox didn't say, nothing when it was like that already.
  void _restoreSwitch(Macro m, String phase) => _queueSwitch(() async {
    final before = _switchWas.remove(m.id);
    if (before == null) return;
    final back = before.was ?? !m.curboxEnable;
    if (back == m.curboxEnable) {
      _log(m, phase, '${m.curboxSwitchName(back)}: left as it was', 'OK');
      return;
    }
    final r = await setCurboxSwitch(
      m.curboxAction,
      target: m.curboxGroup,
      enable: back,
    );
    _log(m, phase, 'Put back: ${m.curboxSwitchName(back)}', r.answer);
  });

  /// Called with the run's state after every change that the widget shows;
  /// null when no timer runs. Set by the home-screen widget.
  void Function(TimerRun? run)? onState;

  /// Keeps the background service's notification in step with the run
  /// (phase name and a live countdown), or stops it when the run is over.
  /// The service is what keeps the timer going with the app in the
  /// background or the screen off.
  ///
  /// [newPhase] marks a phase change, which pops up a notification in
  /// "New phase" mode while the app isn't on screen.
  void _sync({bool newPhase = false}) {
    _updateDiscord();
    _updateBlocked();
    final r = _run;
    onState?.call(r == null || r.finished ? null : r);
    if (r == null || r.finished) {
      stopRunning();
      return;
    }
    final c = r.current;
    if (c == null) return;
    _lastSync = DateTime.now();
    final mode = settings.notifications;
    // No pop-ups while the app is in front, or pinned on top (the timer
    // is already in view then).
    final quiet = _visible || (isDesktop && settings.alwaysOnTop);
    final name = phaseWithGroup(r);
    final count = phaseCountText(r);
    final round = switch (roundText(r)) {
      final t? => ' · $t',
      null => '',
    };
    showRunning(
      mode: mode.name,
      title: r.preset.name,
      text: r.paused ? '$name · paused' : '$name · $count$round',
      endsAt: r.endsAt,
      progress: mode == NotificationMode.progress ? r.progress : null,
      newPhase: newPhase && !quiet,
      appVisible: quiet,
      endsText: switch (r.endsAt) {
        _ when r.paused => 'paused',
        final e? =>
          'ends ${e.hour}:${e.minute.toString().padLeft(2, '0')}:${e.second.toString().padLeft(2, '0')}',
        null => '',
      },
      phaseTitle: name,
      phaseText: phaseNotice(r),
    );
  }

  /// This device's apps blocked now (ids), as last sent.
  Set<String> _blocked = const {};

  /// Blocks the current phase's apps and its groups' (paused too), or
  /// none when no timer runs. Only changes are sent.
  void _updateBlocked() {
    final platform = blockerPlatform;
    if (platform == null) return;
    final r = _run;
    final now = {
      if (r != null)
        for (final a in r.blockedApps)
          if (a.platform == platform) a.id,
    };
    if (setEquals(now, _blocked)) return;
    _blocked = now;
    blocker.setBlocked(now);
  }

  /// Shows the current phase on Discord (paused: without an end), or
  /// clears it when no timer runs; disconnects when the setting is off.
  /// Unchanged states are not sent again.
  void _updateDiscord() {
    if (!discordSupported) return;
    if (!settings.discordStatus) {
      if (_discordOn) discord.close();
      _discordOn = false;
      return;
    }
    _discordOn = true;
    final r = _run;
    final c = r?.current;
    discord.set(
      r == null || r.finished || c == null
          ? null
          : DiscordActivity(phase: phaseTitle(r), endsAt: r.endsAt),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    settings.removeListener(_updateDiscord);
    if (_discordOn) discord.close();
    if (_blocked.isNotEmpty) blocker.setBlocked(const {});
    _ticker?.cancel();
    super.dispose();
  }
}
