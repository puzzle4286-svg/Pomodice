// Maths on dice expressions and phases: distributions for the preview
// chart, value ranges for summaries.

import 'dart:math';

import 'preset.dart';

/// Shape of a dice expression's outcomes, bucketed into at most
/// [maxBars] bars for drawing. [exact] is false for very large dice,
/// where a normal curve stands in.
class Distribution {
  const Distribution({
    required this.low,
    required this.high,
    required this.bars,
    required this.exact,
  });

  final int low;
  final int high;

  /// Relative heights (the tallest is 1), low to high.
  final List<double> bars;
  final bool exact;

  static const maxBars = 48;

  static Distribution of(DiceExpr e) {
    final low = e.low;
    final high = e.high;
    final span = high - low + 1;
    // Cost of exact convolution: each die × its faces × the current span.
    var work = 0;
    for (final t in e.terms) {
      work += t.count * (t.max - t.min + 1) * span;
    }
    final List<double> pmf;
    final exact = work <= 3000000;
    if (exact) {
      var dist = <double>[1];
      for (final t in e.terms) {
        final faces = t.max - t.min + 1;
        for (var i = 0; i < t.count; i++) {
          final next = List<double>.filled(dist.length + faces - 1, 0);
          for (var a = 0; a < dist.length; a++) {
            final p = dist[a] / faces;
            if (p == 0) continue;
            for (var f = 0; f < faces; f++) {
              next[a + f] += p;
            }
          }
          dist = next;
        }
      }
      pmf = dist;
    } else {
      // Normal approximation (central limit theorem).
      var variance = 0.0;
      for (final t in e.terms) {
        final n = t.max - t.min + 1;
        variance += t.count * (n * n - 1) / 12;
      }
      final sd = sqrt(variance);
      final mean = e.mean;
      pmf = [
        for (var i = 0; i < min(span, 4000); i++)
          exp(-pow((low + i * span / min(span, 4000) - mean) / sd, 2) / 2),
      ];
    }
    // Bucket into at most maxBars bars.
    final n = min(pmf.length, maxBars);
    final bars = List<double>.filled(n, 0);
    for (var i = 0; i < pmf.length; i++) {
      bars[(i * n) ~/ pmf.length] += pmf[i];
    }
    final top = bars.fold<double>(0, max);
    return Distribution(
      low: low,
      high: high,
      bars: [for (final b in bars) top == 0 ? 0 : b / top],
      exact: exact,
    );
  }
}

/// Possible length of a phase in seconds, given the previous phase's range.
({int low, int high}) phaseRange(Phase p, ({int low, int high}) previous) =>
    switch (p) {
      FixedPhase(:final seconds) => (low: seconds, high: seconds),
      RandomPhase(:final dice, :final unit) => (
        low: dice.low * unit.secs,
        high: dice.high * unit.secs,
      ),
      MultiplyPhase(:final random, :final factor, :final dice) =>
        random
            ? (low: previous.low * dice.low, high: previous.high * dice.high)
            : (
                low: (previous.low * factor).round(),
                high: (previous.high * factor).round(),
              ),
    };

typedef Range = ({int low, int high});

/// Possible lengths, in seconds: of each step (a group's covers all its
/// rounds, or one round when it is endless), of each phase in
/// [Preset.phases] order, and of the whole run (one round when the timer
/// is endless). A step that runs several times gets the widest range
/// it can have. [endless]: an endless group is reached, so the
/// run never ends.
({
  Map<TimerStep, Range> steps,
  List<Range> phases,
  int low,
  int high,
  bool endless,
})
presetRanges(Preset preset) {
  var endless = false;
  final ranges = Map<TimerStep, Range>.identity();
  void widen(TimerStep s, Range r) {
    final old = ranges[s];
    ranges[s] = old == null
        ? r
        : (low: min(old.low, r.low), high: max(old.high, r.high));
  }

  // Runs [steps] [repeat] times from the previous phase's range [prev];
  // returns the total and the last phase's range.
  ({Range total, Range last}) run(
    List<TimerStep> steps,
    int repeat,
    Range prev,
  ) {
    var low = 0, high = 0;
    // Endless: one round stands for it.
    if (repeat == 0) {
      endless = true;
      repeat = 1;
    }
    for (var pass = 1; pass <= repeat; pass++) {
      // Many rounds: the rest are taken to be like the last one, so deep
      // nesting stays cheap.
      if (pass > 20) {
        final per = (low: low ~/ (pass - 1), high: high ~/ (pass - 1));
        low += per.low * (repeat - pass + 1);
        high += per.high * (repeat - pass + 1);
        break;
      }
      for (final s in steps) {
        final Range r;
        switch (s) {
          case PhaseGroup(:final steps, :final repeat):
            final g = run(steps, repeat, prev);
            r = g.total;
            prev = g.last;
          case final Phase p:
            r = phaseRange(p, prev);
            prev = r;
        }
        widen(s, r);
        low += r.low;
        high += r.high;
      }
    }
    return (total: (low: low, high: high), last: prev);
  }

  Range total;
  if (preset.loop) {
    // A leading multiply in a loop uses the round's last phase; a first
    // pass finds it.
    final seed = run(preset.steps, 1, (low: 0, high: 0)).last;
    ranges.clear();
    total = run(preset.steps, 1, seed).total;
  } else {
    total = run(preset.steps, preset.repeat, (low: 0, high: 0)).total;
  }
  return (
    steps: ranges,
    phases: [for (final p in preset.phases) ranges[p] ?? (low: 0, high: 0)],
    low: total.low,
    high: total.high,
    endless: endless,
  );
}
