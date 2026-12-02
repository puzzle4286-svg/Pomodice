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
import '../engine/run_controller.dart';
import '../util/format.dart';
import 'home_screen.dart' show PinButton, phaseIcon;
import '../platform/window.dart';
import 'layout.dart';

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key, required this.preset});

  final Preset preset;

  /// Id of the timer on screen now, if any (the home-screen widget doesn't
  /// restart a timer that is already running).
  static String? runningPresetId;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen>
    with SingleTickerProviderStateMixin {
  /// Bumped every frame while running, so the ring repaints smoothly
  /// without rebuilding the whole screen.
  final _frame = ValueNotifier<int>(0);
  late final Ticker _frames = createTicker((_) {
    if (!_run.paused && !_run.finished) _frame.value++;
  });

  late final RunController _controller = AppScope.of(context).runs;

  /// The run this screen shows. When it is stopped or replaced elsewhere
  /// (the widget, Recents), the screen closes.
  late TimerRun _run;

  @override
  void initState() {
    super.initState();
    TimerScreen.runningPresetId = widget.preset.id;
    // After the first frame: the controller comes from the widget tree.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _frames.start();
    });
  }

  bool _attached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_attached) return;
    _attached = true;
    // Shows the timer already running for this preset (started from the
    // widget), else starts it.
    final current = _controller.run;
    if (current == null ||
        current.preset.id != widget.preset.id ||
        current.finished) {
      _controller.start(widget.preset);
    }
    _run = _controller.run!;
    _controller.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final current = _controller.run;
    if (current == null || current.preset.id != widget.preset.id) {
      _close();
      return;
    }
    _run = current; // "Run again" makes a new run
    if (_run.finished) _stopFrames();
    if (!_run.finished && !_frames.isActive) _frames.start();
    setState(() {});
  }

  /// Leaves this screen once, if it is still the one on top of its route.
  bool _closing = false;
  void _close() {
    if (_closing) return;
    _closing = true;
    if (TimerScreen.runningPresetId == widget.preset.id) {
      TimerScreen.runningPresetId = null;
    }
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    if (TimerScreen.runningPresetId == widget.preset.id) {
      TimerScreen.runningPresetId = null;
    }
    // Leaving the screen stops its timer, unless something else replaced it.
    if (identical(_controller.run?.preset, widget.preset) ||
        _controller.run?.preset.id == widget.preset.id) {
      _controller.removeListener(_changed);
      _controller.stop();
    }
    _frames.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _restart() => _controller.restart();
  void _togglePause() => _controller.togglePause();
  void _skip() => _controller.skip();

  void _stopFrames() {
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
      onAgain: _restart,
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
          if (_run.finished) _restart();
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
              onTap: _run.finished ? _restart : _togglePause,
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
            run.finished ? '' : groupText(run) ?? '',
            style: theme.textTheme.titleLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Text(
            phaseTitle(run),
            style: theme.textTheme.displaySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            run.finished
                ? 'All phases finished'
                : c == null
                ? ''
                : phaseCountText(run),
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

/// The line under the phase counter: "Round 2 of 4" when the current
/// group (or the timer) repeats. While paused a pause icon hangs off its
/// right, or sits in the middle when there is no round. The line is
/// always there, so pausing or a phase without rounds never moves or
/// resizes the text above.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.run, required this.style});

  final TimerRun run;

  /// Matches the phase counter, so both stay readable on a tiny ring.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final paused = run.paused && !run.finished;
    final round = run.finished ? null : roundText(run);
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final size = (style?.fontSize ?? 16) * 1.2;
    final icon = Visibility(
      visible: paused,
      child: Icon(
        Icons.pause_rounded,
        semanticLabel: 'Paused',
        size: size,
        color: color,
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Text(
          round ?? ' ',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style?.copyWith(
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (round == null)
          Positioned.fill(
            child: OverflowBox(
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: icon,
            ),
          )
        else
          Positioned(right: -(size + 6), top: 0, bottom: 0, child: icon),
      ],
    );
  }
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
    final title = phaseTitle(run);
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
        final clockStyle = theme.textTheme.displayLarge?.copyWith(
          fontWeight: FontWeight.w500,
          color: run.paused ? scheme.onSurfaceVariant : scheme.primary,
          fontFeatures: const [FontFeature.tabularFigures()],
          shadows: run.paused ? null : Neon.textGlow(context, scheme.primary),
        );
        final clockWidth = (TextPainter(
          text: TextSpan(text: '0:00:00', style: clockStyle),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout()).width.ceilToDouble();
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
                  // Always the same lines at the same width (the clock at
                  // 0:00:00), so the text is the same size for every
                  // phase; a longer line is cut short with "…".
                  child: SizedBox(
                    width: clockWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Line(
                          run.finished ? '' : groupText(run) ?? '',
                          style: label,
                        ),
                        _Line(title, style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 4),
                        _Blink(
                          on: run.paused && !run.finished,
                          child: Text(
                            formatClock(run.remaining),
                            style: clockStyle,
                            maxLines: 1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _Line(
                          run.finished
                              ? 'All phases finished'
                              : phaseCountText(run),
                          style: label,
                        ),
                        _StatusLine(run: run, style: label),
                      ],
                    ),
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

/// One line of the ring's text, centred; "…" when too long. An empty
/// line keeps its height.
class _Line extends StatelessWidget {
  const _Line(this.text, {required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text.isEmpty ? ' ' : text,
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
  );
}

/// While [on], [child] blinks: shown one second, hidden the next, on the
/// wall clock like the home-screen widget.
class _Blink extends StatefulWidget {
  const _Blink({required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> {
  Timer? _timer;

  bool get _shown => !widget.on || DateTime.now().second.isEven;

  void _schedule() {
    _timer?.cancel();
    if (!widget.on) return;
    final now = DateTime.now();
    _timer = Timer(Duration(milliseconds: 1000 - now.millisecond + 5), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_Blink old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Visibility(
    visible: _shown,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: widget.child,
  );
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

    final upcoming = upcomingPhases(run);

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
