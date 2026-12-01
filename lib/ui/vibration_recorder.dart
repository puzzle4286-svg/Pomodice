// Record a vibration by holding a pad: the phone buzzes while you hold and
// pauses when you let go. The whole pattern, pauses included, is capped
// at CustomVibration.maxMs (5 s).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/settings.dart';
import '../models/sound.dart';
import '../platform/alerts.dart';
import 'home_screen.dart' show contentMaxWidth;
import 'layout.dart';

/// Clock for the recorder; replaced in tests.
@visibleForTesting
Stopwatch Function() recorderClock = Stopwatch.new;

class VibrationRecorder extends StatefulWidget {
  const VibrationRecorder({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<VibrationRecorder> createState() => _VibrationRecorderState();
}

class _VibrationRecorderState extends State<VibrationRecorder> {
  static const _max = CustomVibration.maxMs;

  /// Shortest buzz kept, so a quick tap still registers.
  static const _minPulse = 20;

  final _name = TextEditingController();

  /// Runs from the first press.
  Stopwatch? _clock;

  /// Press and release times in ms: [press, release, press, …].
  final _marks = <int>[];
  Timer? _tick;

  bool get _held => _marks.length.isOdd;
  int get _now => (_clock?.elapsedMilliseconds ?? 0).clamp(0, _max);

  /// Time since the first press, pauses included; the countdown runs
  /// from here whether or not the pad is held.
  int get _used => _clock == null ? 0 : _now;
  bool get _full => _used >= _max;

  /// Off/on milliseconds, starting with a pause of 0.
  List<int> get _pattern {
    final m = [..._marks, if (_held) _now];
    final out = <int>[0];
    for (var i = 0; i + 1 < m.length; i += 2) {
      if (i > 0) out.add(m[i] - m[i - 1]);
      out.add((m[i + 1] - m[i]).clamp(_minPulse, _max));
    }
    return CustomVibration.clampPattern(out);
  }

  @override
  void dispose() {
    _tick?.cancel();
    if (_held) stopVibration();
    _name.dispose();
    super.dispose();
  }

  void _press() {
    final first = _clock == null;
    final clock = _clock ??= recorderClock()..start();
    final t = clock.elapsedMilliseconds;
    if (_held || t >= _max) return;
    HapticFeedback.selectionClick();
    setState(() => _marks.add(t));
    vibratePattern([0, _max - t]);
    // One countdown from the first press until the time is up.
    if (first) {
      _tick = Timer.periodic(const Duration(milliseconds: 30), (_) {
        if (_now >= _max) {
          _tick?.cancel();
          _release();
        }
        setState(() {});
      });
    }
  }

  void _release() {
    if (!_held) return;
    stopVibration();
    setState(() => _marks.add(_now));
  }

  void _clear() {
    _tick?.cancel();
    if (_held) stopVibration();
    setState(() {
      _marks.clear();
      _clock = null;
    });
  }

  bool get _canSave => _marks.length >= 2 && _name.text.trim().isNotEmpty;

  void _save() {
    widget.settings.addVibration(label: _name.text.trim(), pattern: _pattern);
    Navigator.pop(context);
  }

  String _secs(int ms) => (ms / 1000).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasPattern = _marks.length >= 2;
    return Scaffold(
      appBar: AppBar(
        title: const Text('New vibration'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ListenableBuilder(
              listenable: _name,
              builder: (_, _) => FilledButton(
                onPressed: _canSave && !_held ? _save : null,
                child: const Text('Save'),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _name,
                  maxLength: 30,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Knock knock',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Hold to vibrate, let go to pause',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Up to 5 seconds, pauses included.'
                  '${isMobilePlatform ? '' : ' Vibration has no effect on '
                            'desktop, but you can record one for your phone.'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                _PatternBar(pattern: _pattern, elapsed: _used, max: _max),
                const SizedBox(height: 4),
                Text(
                  _full
                      ? 'Time is up'
                      : _clock == null
                      ? '${_secs(_max)} s · starts with your first press'
                      : '${_secs(_max - _used)} s left',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 24),
                Center(child: _pad(scheme)),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: hasPattern && !_held ? _clear : null,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Start over'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: hasPattern && !_held
                          ? () => vibratePattern(_pattern)
                          : null,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pad(ColorScheme scheme) {
    final active = _held;
    final disabled = _full && !active;
    return Semantics(
      button: true,
      label: disabled
          ? 'Full. Start over to record again'
          : 'Hold to vibrate${active ? ', vibrating' : ''}. '
                '${_secs(_max - _used)} seconds left',
      excludeSemantics: true,
      child: Listener(
        onPointerDown: (_) => _press(),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          width: 160,
          height: 160,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? scheme.primary
                : disabled
                ? scheme.surfaceContainerHighest
                : scheme.surfaceContainerHigh,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                active ? Icons.vibration : Icons.touch_app_outlined,
                size: 40,
                color: active
                    ? scheme.onPrimary
                    : disabled
                    ? scheme.onSurfaceVariant
                    : scheme.onSurface,
              ),
              const SizedBox(height: 8),
              Text(
                disabled ? 'Full' : 'Hold',
                style: TextStyle(
                  color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pattern drawn over 5 s: buzzes in the accent colour, pauses and
/// unused time as the track.
class _PatternBar extends StatelessWidget {
  const _PatternBar({
    required this.pattern,
    required this.elapsed,
    required this.max,
  });

  final List<int> pattern;

  /// Time since the first press, shown as a light fill behind the buzzes.
  final int elapsed;
  final int max;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var used = 0;
    final parts = <Widget>[];
    for (var i = 0; i < pattern.length; i++) {
      final ms = pattern[i];
      if (ms <= 0) continue;
      used += ms;
      parts.add(
        Expanded(
          flex: ms,
          child: ColoredBox(
            color: i.isOdd ? scheme.primary : Colors.transparent,
          ),
        ),
      );
    }
    if (used < max) {
      parts.add(Expanded(flex: max - used, child: const SizedBox()));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: SizedBox(
          height: 24,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (elapsed / max).clamp(0.0, 1.0),
                child: ColoredBox(
                  color: scheme.primary.withValues(alpha: 0.25),
                ),
              ),
              Row(children: parts),
            ],
          ),
        ),
      ),
    );
  }
}
