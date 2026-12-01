// The running timer: big countdown in a ring, what was rolled, what's
// next, and Stop / Pause / Skip at the bottom.

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/settings.dart';
import '../app/theme/house_theme.dart';
import '../engine/timer_run.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'home_screen.dart' show PinButton, phaseIcon;
import '../platform/alerts.dart';
import '../platform/window.dart';
import 'layout.dart';

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key, required this.preset});

  final Preset preset;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// Bumped every frame while running, so the ring repaints smoothly
  /// without rebuilding the whole screen.
  final _frame = ValueNotifier<int>(0);
  late final Ticker _frames = createTicker((_) {
    if (!_run.paused && !_run.finished) _frame.value++;
  });
  late TimerRun _run;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restart();
  }

  void _restart() {
    _run = TimerRun(widget.preset)..start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    if (!_frames.isActive) _frames.start();
    // With "Start of phase", the first phase gets its sound too.
    // After the first frame: settings come from the widget tree.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _alert(starting: true);
      _syncBackground();
    });
  }

  /// Keeps the background service's notification in step with the run
  /// (phase name and a live countdown), or stops it when the run is over.
  /// The service is what keeps the timer going with the app in the
  /// background or the screen off.
  ///
  /// [newPhase] marks a phase change, which pops up a notification in
  /// "New phase" mode while the app isn't on screen.
  void _syncBackground({bool newPhase = false}) {
    if (_run.finished) {
      stopRunning();
      return;
    }
    final c = _run.current;
    if (c == null) return;
    _lastSync = DateTime.now();
    final settings = AppScope.of(context).settings;
    final mode = settings.notifications;
    // No pop-ups while the app is in front, or pinned on top (the timer
    // is already in view then).
    final quiet = _visible || (isDesktop && settings.alwaysOnTop);
    final name = _phaseTitle(_run);
    final count = 'Phase ${c.index + 1} of ${widget.preset.phases.length}';
    final round = widget.preset.loop ? ' · round ${_run.round}' : '';
    showRunning(
      mode: mode.name,
      title: widget.preset.name,
      text: _run.paused ? '$name · paused' : '$name · $count$round',
      endsAt: _run.endsAt,
      progress: mode == NotificationMode.progress ? _run.progress : null,
      newPhase: newPhase && !quiet,
      appVisible: quiet,
      endsText: switch (_run.endsAt) {
        _ when _run.paused => 'paused',
        final e? =>
          'ends ${e.hour}:${e.minute.toString().padLeft(2, '0')}:${e.second.toString().padLeft(2, '0')}',
        null => '',
      },
      phaseTitle: name,
      phaseText: '$count$round · ${widget.preset.name}',
    );
  }

  /// When the notification was last updated, to move its progress bar
  /// every few seconds.
  DateTime _lastSync = DateTime.now();

  /// Whether the app is on screen (no phase pop-ups then).
  bool _visible = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) _tick(quiet: true);
  }

  void _tick({bool quiet = false}) {
    final done = _run.tick();
    if (done > 0) {
      if (!quiet) _alert();
      _syncBackground(newPhase: true);
    } else if (!_run.paused &&
        !_run.finished &&
        DateTime.now().difference(_lastSync) > const Duration(seconds: 5) &&
        AppScope.of(context).settings.notifications ==
            NotificationMode.progress) {
      _syncBackground(); // move the progress bar
    }
    if (_run.finished) _stopTicking();
    if (mounted) setState(() {});
  }

  /// Sound and vibration for a phase change, each at the moment chosen in
  /// Settings. The sound belongs to the phase that just ended, or to the
  /// one that just started; with "Phase start", the end of a run-once timer
  /// plays the default sound. [starting] is the very start of a run, which
  /// only alerts for "Phase start".
  Future<void> _alert({bool starting = false}) async {
    final s = AppScope.of(context).settings;
    bool fires(AlertTiming t) =>
        t != AlertTiming.off && (!starting || t == AlertTiming.start);
    // The phase whose own choice applies: the one starting, or the one
    // that just ended. None at the end of a run in start mode → default.
    Phase? phaseFor(AlertTiming t) {
      final i = t == AlertTiming.start
          ? (_run.finished ? null : _run.current?.index)
          : _run.lastEndedIndex;
      return i == null ? null : widget.preset.phases[i];
    }

    if (fires(s.vibrateTiming)) {
      vibrate(s.vibrationFor(phaseFor(s.vibrateTiming)?.vibration));
    }
    if (fires(s.soundTiming)) {
      await playSound(s.soundFor(phaseFor(s.soundTiming)?.sound));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _frames.dispose();
    _frame.dispose();
    stopRunning();
    super.dispose();
  }

  void _togglePause() {
    setState(() => _run.paused ? _run.resume() : _run.pause());
    _syncBackground();
  }

  void _skip() {
    setState(_run.skip);
    _alert(); // the skipped phase's sound, as if it had ended
    if (_run.finished) _stopTicking();
    _syncBackground();
  }

  void _stopTicking() {
    _ticker?.cancel();
    _frames.stop();
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final preset = widget.preset;
    final color = Color(preset.color);
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final minimal = AppScope.of(context).settings.minimal;

    final ring = _Ring(run: _run, color: color, repaint: _frame);
    final info = _Info(run: _run, preset: preset);
    final controls = _Controls(
      run: _run,
      onStop: () => Navigator.pop(context),
      onPause: _togglePause,
      onSkip: _skip,
      onAgain: () => setState(_restart),
    );

    // Keyboard: Space pauses or resumes, → skips, Enter runs again when
    // done. Escape (stop) is handled app-wide.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (!_run.finished) _togglePause();
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (!_run.finished) _skip();
        },
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (_run.finished) setState(_restart);
        },
      },
      child: Focus(
        autofocus: true,
        child: _scaffold(
          context,
          preset,
          color,
          landscape,
          minimal,
          ring,
          info,
          controls,
          theme,
          scheme,
        ),
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    Preset preset,
    Color color,
    bool landscape,
    bool minimal,
    Widget ring,
    Widget info,
    Widget controls,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    // Tiny desktop window: only the ring (or, in minimal mode, the phase
    // name). Click it to pause or resume; keys still work.
    if (isTinyWindow(context)) {
      return Scaffold(
        body: SafeArea(
          child: Tooltip(
            message: _run.finished
                ? 'Click to run again'
                : _run.paused
                ? 'Click to resume'
                : 'Click to pause',
            waitDuration: const Duration(seconds: 1),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _run.finished ? () => setState(_restart) : _togglePause,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: minimal
                    // Centre: the body hands down loose constraints, so
                    // the FittedBox alone would sit at the top.
                    ? Center(
                        child: FittedBox(child: _Minimal(run: _run)),
                      )
                    : ring,
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ActivityDot(color: color, size: 14),
            const SizedBox(width: 12),
            Flexible(child: Text(preset.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [if (isDesktop) const PinButton()],
      ),
      // A tap anywhere that isn't a button pauses or resumes.
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _run.finished ? null : _togglePause,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: minimal
                // Text in the middle of the screen, buttons at the bottom.
                ? Stack(
                    children: [
                      _Minimal(run: _run),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: controls,
                        ),
                      ),
                    ],
                  )
                : landscape
                ? Row(
                    children: [
                      Expanded(child: ring),
                      const SizedBox(width: 24),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: info),
                            const SizedBox(height: 16),
                            controls,
                          ],
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 5, child: ring),
                          const SizedBox(height: 16),
                          Expanded(flex: 3, child: info),
                          const SizedBox(height: 16),
                          controls,
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Minimal mode: the phase name and which phase it is, nothing else.
class _Minimal extends StatelessWidget {
  const _Minimal({required this.run});

  final TimerRun run;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = run.current;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _phaseTitle(run),
            style: theme.textTheme.displaySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            run.finished
                ? 'All phases finished'
                : c == null
                ? ''
                : 'Phase ${c.index + 1} of ${run.preset.phases.length}',
            style: theme.textTheme.titleLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          _StatusLine(run: run, style: theme.textTheme.titleLarge),
        ],
      ),
    );
  }
}

/// The line under the phase counter: "Round N" when looping, with the
/// pause icon beside it while paused; otherwise just the pause icon.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.run, required this.style});

  final TimerRun run;

  /// Matches the phase counter, so both stay readable on a tiny ring.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final paused = run.paused && !run.finished;
    if (!run.preset.loop) return _PausedLabel(paused: paused, style: style);
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    // An invisible twin on the left balances the icon on the right, so
    // the text stays centred and nothing shifts or resizes on pause.
    Widget icon(bool visible) => Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Icon(
        Icons.pause_rounded,
        semanticLabel: visible ? 'Paused' : null,
        size: (style?.fontSize ?? 16) * 1.2,
        color: color,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon(false),
          const SizedBox(width: 6),
          Text(
            'Round ${run.round}',
            style: style?.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          icon(paused),
        ],
      ),
    );
  }
}

/// A pause icon under the phase counter while paused. Its space is always
/// kept, so pausing doesn't shift (or, in the ring, resize) the text above.
class _PausedLabel extends StatelessWidget {
  const _PausedLabel({required this.paused, required this.style});

  final bool paused;

  /// Sizes the icon to match this text.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: paused,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Icon(
          Icons.pause_rounded,
          semanticLabel: 'Paused',
          size: (style?.fontSize ?? 16) * 1.6,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// "Focus", or "Random phase" when unnamed, or "Done".
String _phaseTitle(TimerRun run) {
  if (run.finished) return 'Done';
  final c = run.current;
  if (c == null) return '';
  final phase = run.preset.phases[c.index];
  return phase.label.isNotEmpty
      ? phase.label
      : '${phaseKindLabel(phase.kind)} phase';
}

/// Progress ring with the countdown in the middle.
class _Ring extends StatelessWidget {
  const _Ring({required this.run, required this.color, required this.repaint});

  final TimerRun run;
  final Color color;
  final Listenable repaint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = run.current;
    final title = _phaseTitle(run);
    return LayoutBuilder(
      builder: (context, box) {
        final d = min(box.maxWidth, box.maxHeight);
        // Everything below is scaled down to fit the ring, and the clock's
        // width sets how far. On a small ring that leaves the phase and
        // round lines too small to read, so they start out bigger there;
        // there is spare height, so the clock keeps its size.
        final base = theme.textTheme.titleLarge;
        final label = base?.copyWith(
          fontSize: (base.fontSize ?? 22) * (360 / d).clamp(1.0, 1.5),
          color: scheme.onSurfaceVariant,
        );
        return Center(
          child: SizedBox.square(
            dimension: d,
            child: CustomPaint(
              painter: _RingPainter(
                run: run,
                repaint: repaint,
                color: run.paused ? color.withValues(alpha: 0.5) : color,
                track: scheme.surfaceContainerHighest,
                glow: Neon.of(context),
                shape: AppScope.of(context).settings.timerShape,
              ),
              child: Padding(
                // The text grows and shrinks with the ring.
                padding: EdgeInsets.all(d * 0.17),
                child: FittedBox(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.headlineSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatClock(run.remaining),
                        style: theme.textTheme.displayLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: run.paused
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          shadows: run.paused
                              ? null
                              : Neon.textGlow(context, scheme.primary),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        run.finished
                            ? 'All phases finished'
                            : 'Phase ${c!.index + 1} of ${run.preset.phases.length}',
                        style: label,
                      ),
                      _StatusLine(run: run, style: label),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.run,
    required Listenable repaint,
    required this.color,
    required this.track,
    required this.glow,
    required this.shape,
  }) : super(repaint: repaint);

  /// Read at paint time, so each frame shows the exact progress.
  final TimerRun run;
  final Color color;
  final Color track;
  final bool glow;
  final TimerShape shape;

  /// The whole outline, clockwise from the top centre (where progress
  /// starts). Rounded: corners like the app icon's.
  Path _outline(Rect r) {
    if (shape == TimerShape.circle) {
      return Path()..addArc(r, -pi / 2, 2 * pi - 1e-6);
    }
    final c = r.shortestSide * 14 / 64;
    return Path()
      ..moveTo(r.center.dx, r.top)
      ..lineTo(r.right - c, r.top)
      ..arcToPoint(Offset(r.right, r.top + c), radius: Radius.circular(c))
      ..lineTo(r.right, r.bottom - c)
      ..arcToPoint(Offset(r.right - c, r.bottom), radius: Radius.circular(c))
      ..lineTo(r.left + c, r.bottom)
      ..arcToPoint(Offset(r.left, r.bottom - c), radius: Radius.circular(c))
      ..lineTo(r.left, r.top + c)
      ..arcToPoint(Offset(r.left + c, r.top), radius: Radius.circular(c))
      ..lineTo(r.center.dx, r.top);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Thicker on big rings so it keeps its weight.
    final stroke = max(10.0, size.shortestSide * 0.016);
    final rect = Offset.zero & size;
    final outline = _outline(rect.deflate(stroke / 2 + (glow ? 8 : 0)));
    canvas.drawPath(
      outline,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    final progress = run.progress;
    if (progress <= 0) return;
    final metric = outline.computeMetrics().first;
    final done = metric.extractPath(0, metric.length * progress.clamp(0, 1));
    if (glow) {
      canvas.drawPath(
        done,
        Paint()
          ..color = color.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke
          ..maskFilter = Neon.painterGlow,
      );
    }
    canvas.drawPath(
      done,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.run != run ||
      old.color != color ||
      old.track != track ||
      old.glow != glow ||
      old.shape != shape;
}

/// What was rolled for this phase, and the phases coming up.
class _Info extends StatelessWidget {
  const _Info({required this.run, required this.preset});

  final TimerRun run;
  final Preset preset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = run.current;
    final color = Color(preset.color);
    final ranges = presetRanges(preset).phases;

    final upcoming = <int>[];
    if (c != null && !run.finished) {
      var i = c.index;
      for (
        var n = 0;
        n < min(3, preset.phases.length - (preset.loop ? 0 : 0));
        n++
      ) {
        i++;
        if (i >= preset.phases.length) {
          if (!preset.loop) break;
          i = 0;
        }
        upcoming.add(i);
      }
    }

    return ListView(
      children: [
        if (c != null && !run.finished)
          Text(
            '${c.detail} · ${formatTotal(c.seconds)}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        if (upcoming.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Up next',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          for (final i in upcoming)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: EntryStrip(
                color: color,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(phaseIcon(preset.phases[i].kind), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        preset.phases[i].label.isEmpty
                            ? phaseSummary(preset.phases[i])
                            : '${preset.phases[i].label} · ${phaseSummary(preset.phases[i])}',
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      preset.phases[i] is MultiplyPhase
                          ? '?'
                          : formatRange(ranges[i].low, ranges[i].high),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ] else if (c != null && !run.finished && !preset.loop) ...[
          const SizedBox(height: 16),
          Text(
            'Last phase',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.run,
    required this.onStop,
    required this.onPause,
    required this.onSkip,
    required this.onAgain,
  });

  final TimerRun run;
  final VoidCallback onStop;
  final VoidCallback onPause;
  final VoidCallback onSkip;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    const tall = Size.fromHeight(56);
    if (run.finished) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: tall),
              onPressed: onStop,
              child: const Text('Close'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: tall),
              onPressed: onAgain,
              icon: const Icon(Icons.replay),
              label: const Text('Run again'),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: _SideButton(
            icon: Icons.stop,
            label: 'Stop',
            onPressed: onStop,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: tall),
            onPressed: onPause,
            icon: Icon(run.paused ? Icons.play_arrow : Icons.pause),
            label: Text(run.paused ? 'Resume' : 'Pause'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SideButton(
            icon: Icons.skip_next,
            label: 'Skip',
            onPressed: onSkip,
          ),
        ),
      ],
    );
  }
}

/// Narrow outlined button with the icon above its label, so the text
/// always fits beside the wide Pause button.
class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      ),
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
          ),
        ],
      ),
    );
  }
}
