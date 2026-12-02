// Duration formats from the house style: live "0:05:09", totals
// "2h 42m", under a minute "45s".

import '../models/preset.dart';

/// Live countdown: H:MM:SS.
String formatClock(Duration d) {
  final s = d.inSeconds < 0 ? 0 : (d.inMilliseconds / 1000).ceil();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
}

/// Compact total: "45s", "5m", "1h 5m", "1d 2h", "1w 3d 4h".
String formatTotal(int seconds) {
  if (seconds <= 0) return '0s';
  if (seconds < 60) return '${seconds}s';
  final units = [
    ('y', 365 * 86400),
    ('mo', 30 * 86400),
    ('w', 7 * 86400),
    ('d', 86400),
    ('h', 3600),
    ('m', 60),
  ];
  var rest = seconds;
  final parts = <String>[];
  for (final (name, size) in units) {
    if (rest >= size) {
      parts.add('${rest ~/ size}$name');
      rest %= size;
    }
  }
  // Keep the seconds only for short times ("1m 30s").
  if (seconds < 600 && rest > 0) parts.add('${rest}s');
  return parts.take(3).join(' ');
}

/// Hours, minutes and seconds with unused units left out:
/// "45s", "20m", "1h 5m 30s", "2h 30s".
String formatHms(int seconds) {
  if (seconds <= 0) return '0s';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  return [if (h > 0) '${h}h', if (m > 0) '${m}m', if (s > 0) '${s}s'].join(' ');
}

/// A range in seconds, always both ends: "2h – 2h", "1m – 20m 30s".
String formatRange(int low, int high) =>
    '${formatHms(low)} – ${formatHms(high)}';

/// A multiplier without needless decimals: 2, 1.5.
String formatFactor(double f) =>
    f == f.roundToDouble() ? f.toInt().toString() : f.toString();

/// One short summary for a phase chip: "5m", "2d20 m", "× 1d12".
String phaseSummary(Phase p) => switch (p) {
  FixedPhase(:final seconds) => formatTotal(seconds),
  RandomPhase(:final dice, :final unit) => '${dice.notation} ${unit.short}',
  MultiplyPhase(:final random, :final factor, :final dice) =>
    random ? '× ${dice.notation}' : '× ${formatFactor(factor)}',
};

/// A whole run's length: "1h – 2h", or "Endless" when a group or the
/// timer is endless.
String formatRunRange(int low, int high, {bool endless = false}) =>
    endless ? 'Endless' : formatRange(low, high);

String phaseKindLabel(PhaseKind k) => switch (k) {
  PhaseKind.fixed => 'Fixed',
  PhaseKind.random => 'Random',
  PhaseKind.multiply => 'Multiply',
};

/// A time of day: "16:05:09".
String clockTime(DateTime t) =>
    '${t.hour}:${t.minute.toString().padLeft(2, '0')}:'
    '${t.second.toString().padLeft(2, '0')}';
