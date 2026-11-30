// The running state of one preset. Pure Dart with an injected clock and
// random source so it can be tested; the timer screen ticks it.
//
// Time is kept as timestamps (when the phase ends), never counted in
// memory, so a suspended app catches up correctly when it comes back.

import 'dart:math';

import '../models/preset.dart';
import '../util/format.dart';

/// What the current phase turned out to be when it started.
class ResolvedPhase {
  const ResolvedPhase({
    required this.index,
    required this.seconds,
    required this.detail,
  });

  /// Position in the preset's phase list.
  final int index;

  /// Length decided for this run of the phase.
  final int seconds;

  /// How it was decided, e.g. "Rolled 27 on 2d20" or "12m × 7".
  final String detail;
}

class TimerRun {
  TimerRun(this.preset, {Random? random, DateTime Function()? clock})
    : _rng = random ?? Random(),
      _now = clock ?? DateTime.now;

  final Preset preset;
  final Random _rng;
  final DateTime Function() _now;

  /// Round number, starting at 1 (only goes up when looping).
  int round = 1;
  ResolvedPhase? current;
  bool finished = false;

  DateTime? _endsAt;
  Duration? _pausedRemaining;

  /// Length of the most recently started phase, for Multiply.
  int _previousSeconds = 0;

  bool get paused => _pausedRemaining != null;

  /// When the current phase ends; null while paused, finished or idle.
  DateTime? get endsAt =>
      finished || paused || current == null ? null : _endsAt;
  bool get started => current != null;

  /// Begins at the first phase.
  void start() {
    if (preset.phases.isEmpty) {
      finished = true;
      return;
    }
    round = 1;
    finished = false;
    _pausedRemaining = null;
    _previousSeconds = 0;
    _begin(0, _now());
  }

  Duration get remaining {
    if (finished || current == null) return Duration.zero;
    if (_pausedRemaining case final r?) return r;
    final left = _endsAt!.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Share of the current phase done, 0–1.
  double get progress {
    final c = current;
    if (c == null || finished) return finished ? 1 : 0;
    final total = c.seconds * 1000;
    return (1 - remaining.inMilliseconds / total).clamp(0.0, 1.0);
  }

  void pause() {
    if (finished || paused || current == null) return;
    _pausedRemaining = remaining;
  }

  void resume() {
    final r = _pausedRemaining;
    if (r == null) return;
    _endsAt = _now().add(r);
    _pausedRemaining = null;
  }

  /// Index of the phase that most recently ended or was skipped (for its
  /// sound).
  int? lastEndedIndex;

  /// Moves on when phases have ended. Returns how many phases finished,
  /// so the caller can chime. Several can finish at once after the app
  /// was asleep; each next phase starts when the one before ended.
  int tick() {
    if (finished || paused || current == null) return 0;
    var done = 0;
    final now = _now();
    while (!finished && !now.isBefore(_endsAt!) && done < 10000) {
      done++;
      lastEndedIndex = current!.index;
      _advance(_endsAt!);
    }
    return done;
  }

  /// Ends the current phase now.
  void skip() {
    if (finished || current == null) return;
    final wasPaused = paused;
    _pausedRemaining = null;
    lastEndedIndex = current!.index;
    _advance(_now());
    if (wasPaused && !finished) _pausedRemaining = remaining;
  }

  void _advance(DateTime from) {
    var next = current!.index + 1;
    if (next >= preset.phases.length) {
      if (!preset.loop) {
        finished = true;
        return;
      }
      next = 0;
      round++;
    }
    _begin(next, from);
  }

  void _begin(int index, DateTime from) {
    final phase = preset.phases[index];
    final (seconds, detail) = switch (phase) {
      FixedPhase(:final seconds) => (seconds, 'Fixed ${formatTotal(seconds)}'),
      RandomPhase(:final dice, :final unit) => () {
        final v = dice.roll(_rng);
        return (
          v * unit.secs,
          'Rolled $v on ${dice.notation} (${unit.label.toLowerCase()})',
        );
      }(),
      MultiplyPhase(:final random, :final factor, :final dice) => () {
        final f = random ? dice.roll(_rng).toDouble() : factor;
        return (
          (_previousSeconds * f).round(),
          '${formatTotal(_previousSeconds)} × ${formatFactor(f)}',
        );
      }(),
    };
    // Never a zero-length phase: a round of zeros would spin forever.
    final s = max(1, seconds);
    _previousSeconds = s;
    current = ResolvedPhase(index: index, seconds: s, detail: detail);
    _endsAt = from.add(Duration(seconds: s));
  }
}
