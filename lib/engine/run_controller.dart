// The one running timer, owned by the app rather than by a screen, so it
// keeps going without one: started from the home-screen widget, or with
// the app closed. The timer screen shows and controls it.
//
// It ticks the run, plays each phase change's sound and vibration, and keeps
// the background service's notification and the widget up to date.

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../app/settings.dart';
import '../models/preset.dart';
import '../models/macro.dart';
import '../platform/alerts.dart';
import '../platform/curbox.dart';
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
/// wrapping round for a looping timer.
List<int> upcomingPhases(TimerRun run, {int count = 3}) {
  final c = run.current;
  if (c == null || run.finished) return const [];
  final n = run.preset.phases.length;
  final out = <int>[];
  var i = c.index;
  while (out.length < count) {
    i++;
    if (i >= n) {
      if (!run.preset.loop) break;
      i = 0;
    }
    out.add(i);
  }
  return out;
}

/// A new phase's notification text: how long it lasts, the counters and
/// what comes next. "4m 12s · Phase 2 of 3 · Round 2\nNext: Rest".
String phaseNotice(TimerRun run) {
  final c = run.current;
  if (c == null) return '';
  final n = run.preset.phases.length;
  final next = upcomingPhases(run, count: 1);
  final facts = [
    formatHms(c.seconds),
    'Phase ${c.index + 1} of $n',
    if (run.preset.loop) 'Round ${run.round}',
  ].join(' · ');
  final after = next.isEmpty
      ? 'Last phase'
      : 'Next: ${phaseName(run.preset.phases[next.first])}';
  return '$facts\n$after';
}

class RunController extends ChangeNotifier with WidgetsBindingObserver {
  RunController(this.settings) {
    WidgetsBinding.instance.addObserver(this);
  }

  final AppSettings settings;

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
      // The phase now ends later: move a Curbox session's end with it.
      final m = r.current == null
          ? null
          : settings.macroById(r.preset.phases[r.current!.index].macro);
      if (m != null &&
          m.kind == MacroKind.curbox &&
          m.curboxAction == CurboxAction.focus &&
          settings.macroTiming != AlertTiming.off) {
        _startCurbox(m);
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

  /// Fires the macros of the phase that [ended] (its index) and, when
  /// [started], of the phase that is now current, each only if its macro
  /// is set to fire at that moment.
  void _macros({int? ended, bool started = false}) {
    final r = _run;
    if (r == null || !macrosSupported) return;
    final phases = r.preset.phases;
    final c = r.current;
    final upcoming = upcomingPhases(r, count: 1);
    String nameAt(int i) => phaseName(phases[i]);
    if (ended != null) {
      final m = settings.macroById(phases[ended].macro);
      // Curbox focus spans its phase whenever macros are on, so it is
      // turned off at the end whichever moment is chosen.
      if (m != null && m.kind == MacroKind.curbox) {
        if (m.curboxAction.isSwitch) {
          _restoreSwitch(m); // even if macros were turned off meanwhile
        } else if (settings.macroTiming != AlertTiming.off) {
          stopCurboxFocus(m.curboxGroup);
        }
      } else if (m != null && settings.macroTiming == AlertTiming.end) {
        fireMacro(
          MacroEvent(
            macro: m,
            event: 'end',
            phase: nameAt(ended),
            timer: r.preset.name,
            // After a stop or the last phase there is no next one.
            next: started && !r.finished && c != null ? nameAt(c.index) : '',
            phaseNumber: ended + 1,
            round: r.round,
          ),
        );
      }
    }
    if (started && c != null && !r.finished) {
      final m = settings.macroById(phases[c.index].macro);
      if (m != null && m.kind == MacroKind.curbox) {
        if (settings.macroTiming != AlertTiming.off) {
          m.curboxAction.isSwitch ? _setSwitch(m) : _startCurbox(m);
        }
      } else if (m != null && settings.macroTiming == AlertTiming.start) {
        fireMacro(
          MacroEvent(
            macro: m,
            event: 'start',
            phase: nameAt(c.index),
            timer: r.preset.name,
            next: upcoming.isEmpty ? '' : nameAt(upcoming.first),
            phaseNumber: c.index + 1,
            round: r.round,
            seconds: c.seconds,
          ),
        );
      }
    }
  }

  /// Curbox focus with [m]'s group until the current phase ends.
  void _startCurbox(Macro m) {
    final r = _run;
    if (r == null || m.curboxGroup.isEmpty) return;
    startCurboxFocus(m.curboxGroup, DateTime.now().add(r.remaining)).then((
      answer,
    ) {
      if (answer != 'OK') debugPrint('Curbox focus not started: $answer');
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

  /// Sets [m]'s Curbox switch for the phase, remembering its state.
  void _setSwitch(Macro m) => _queueSwitch(() async {
    final r = await setCurboxSwitch(
      m.curboxAction,
      target: m.curboxGroup,
      enable: m.curboxEnable,
    );
    if (r.answer == 'OK') {
      // Kept from an earlier set of the same switch if there is one, so
      // the state before the first phase is what comes back.
      _switchWas.putIfAbsent(m.id, () => (was: r.was));
    } else {
      debugPrint('Curbox switch not set: ${r.answer}');
    }
  });

  /// Puts [m]'s switch back as it was before its phase: the other way
  /// when Curbox didn't say, nothing when it was like that already.
  void _restoreSwitch(Macro m) => _queueSwitch(() async {
    final before = _switchWas.remove(m.id);
    if (before == null) return;
    final back = before.was ?? !m.curboxEnable;
    if (back == m.curboxEnable) return;
    final r = await setCurboxSwitch(
      m.curboxAction,
      target: m.curboxGroup,
      enable: back,
    );
    if (r.answer != 'OK') debugPrint('Curbox switch not put back: ${r.answer}');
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
    final name = phaseTitle(r);
    final count = 'Phase ${c.index + 1} of ${r.preset.phases.length}';
    final round = r.preset.loop ? ' · round ${r.round}' : '';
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }
}
