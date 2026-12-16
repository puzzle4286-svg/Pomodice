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

  /// Position in [Preset.phases] (every phase, depth first).
  final int index;

  /// Length decided for this run of the phase.
  final int seconds;

  /// How it was decided, e.g. "Rolled 27 on 2d20" or "12m × 7".
  final String detail;
}

/// One level of the walk: a list of steps, which of them is current,
/// and which of its [repeat] rounds (0: endless) it is in.
class _Level {
  _Level(this.steps, this.repeat, this.offset, [this.label = '', this.group]);

  final List<TimerStep> steps;
  final int repeat;

  /// The group this list belongs to; null for the timer itself.
  final PhaseGroup? group;

  /// The group's name; empty for the timer itself.
  final String label;

  /// Index in [Preset.phases] of this list's first phase.
  final int offset;
  int index = 0;
  int round = 1;

  _Level copy() => _Level(steps, repeat, offset, label, group)
    ..index = index
    ..round = round;

  /// Index in [Preset.phases] of the current step's first phase.
  int get phaseIndex {
    var i = offset;
    for (var k = 0; k < index; k++) {
      i += steps[k].phaseCount;
    }
    return i;
  }
}

/// Where a run is in a preset's tree of steps. Always on a phase, unless
/// [done].
class StepCursor {
  StepCursor._(this._levels);

  /// At the preset's first phase (done at once if it has none).
  factory StepCursor.start(Preset preset) {
    final c = StepCursor._([_Level(preset.steps, preset.repeat, 0)]);
    if (preset.phases.isEmpty) {
      c.done = true;
    } else {
      c._settle();
    }
    return c;
  }

  final List<_Level> _levels;
  bool done = false;

  StepCursor copy() =>
      StepCursor._([for (final l in _levels) l.copy()])..done = done;

  _Level get _inner => _levels.last;

  /// The current phase and its index in [Preset.phases].
  Phase get phase => _inner.steps[_inner.index] as Phase;
  int get index => _inner.phaseIndex;

  /// The timer's own round.
  int get timerRound => _levels.first.round;

  /// Position in the innermost list: phase [phaseNumber] of [phaseTotal]
  /// (a group counts as one), round [round] of [rounds] (0: endless).
  int get phaseNumber => _inner.index + 1;
  int get phaseTotal => _inner.steps.length;
  int get round => _inner.round;
  int get rounds => _inner.repeat;

  /// The timer, then each group the current phase is in (outermost
  /// first): its name (empty for the timer), its round and how many
  /// rounds it has (0: endless).
  List<({String label, int round, int rounds})> get levels => [
    for (final l in _levels) (label: l.label, round: l.round, rounds: l.repeat),
  ];

  /// The groups the current phase is in, outermost first.
  List<PhaseGroup> get groups => [for (final l in _levels) ?l.group];

  /// Moves to the next phase, or sets [done].
  void next() {
    if (done) return;
    _inner.index++;
    _settle();
  }

  /// Goes down into groups and up out of finished ones until on a phase.
  void _settle() {
    while (true) {
      final l = _inner;
      if (l.index >= l.steps.length) {
        l.round++;
        if (l.repeat == 0 || l.round <= l.repeat) {
          l.index = 0;
        } else if (_levels.length == 1) {
          done = true;
          return;
        } else {
          _levels.removeLast();
          _inner.index++;
        }
        continue;
      }
      final s = l.steps[l.index];
      if (s is! PhaseGroup) return;
      if (s.phaseCount == 0) {
        l.index++; // an empty group has nothing to run
      } else {
        _levels.add(
          _Level(
            s.steps,
            max(0, s.repeat),
            l.phaseIndex,
            s.label.isEmpty ? 'Group' : s.label,
            s,
          ),
        );
      }
    }
  }
}

class TimerRun {
  TimerRun(this.preset, {Random? random, DateTime Function()? clock})
    : _rng = random ?? Random(),
      _now = clock ?? DateTime.now;

  final Preset preset;
  final Random _rng;
  final DateTime Function() _now;

  /// The timer's round, starting at 1.
  int get round => _cursor.timerRound;
  ResolvedPhase? current;

  late StepCursor _cursor = StepCursor.start(preset);

  /// Where the run is in its innermost group (or the timer).
  StepCursor get position => _cursor;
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
    _cursor = StepCursor.start(preset);
    if (_cursor.done) {
      finished = true;
      return;
    }
    finished = false;
    _pausedRemaining = null;
    _previousSeconds = 0;
    _begin(_now());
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

  /// The apps blocked right now: the current phase's and those of the
  /// groups it is in, each once. None once finished.
  List<BlockedApp> get blockedApps {
    if (finished || current == null || _cursor.done) return const [];
    final seen = <BlockedApp>{};
    for (final g in _cursor.groups) {
      seen.addAll(g.blockedApps);
    }
    seen.addAll(_cursor.phase.blockedApps);
    return seen.toList();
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

  /// The indexes in [Preset.phases] of the (up to [count]) phases after
  /// the current one.
  List<int> upcoming(int count) {
    if (finished || current == null) return const [];
    final c = _cursor.copy();
    final out = <int>[];
    while (out.length < count) {
      c.next();
      if (c.done) break;
      out.add(c.index);
    }
    return out;
  }

  void _advance(DateTime from) {
    _cursor.next();
    if (_cursor.done) {
      finished = true;
      return;
    }
    _begin(from);
  }

  void _begin(DateTime from) {
    final index = _cursor.index;
    final phase = _cursor.phase;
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
    // Never a zero-length phase: a round of zeros would spin endlessly.
    final s = max(1, seconds);
    _previousSeconds = s;
    current = ResolvedPhase(index: index, seconds: s, detail: detail);
    _endsAt = from.add(Duration(seconds: s));
  }
}
