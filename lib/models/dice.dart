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

/// Ranges for every phase in order, and for one whole round.
({List<({int low, int high})> phases, int low, int high}) presetRanges(
  Preset preset,
) {
  final out = <({int low, int high})>[];
  // A leading multiply in a loop uses the round's last phase; seed with a
  // first pass so that value is known.
  var prev = (low: 0, high: 0);
  if (preset.loop && preset.phases.isNotEmpty) {
    for (final p in preset.phases) {
      prev = phaseRange(p, prev);
    }
  }
  if (!preset.loop) prev = (low: 0, high: 0);
  var low = 0, high = 0;
  for (final p in preset.phases) {
    prev = phaseRange(p, prev);
    out.add(prev);
    low += prev.low;
    high += prev.high;
  }
  return (phases: out, low: low, high: high);
}
