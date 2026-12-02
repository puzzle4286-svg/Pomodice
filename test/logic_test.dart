import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/engine/run_controller.dart';
import 'package:pomodice/engine/timer_run.dart';
import 'package:pomodice/models/dice.dart';
import 'package:pomodice/models/preset.dart';
import 'package:pomodice/util/format.dart';

void main() {
  group('DiceExpr', () {
    const e = DiceExpr(
      terms: [
        DiceTerm(count: 2, min: 1, max: 20),
        DiceTerm(count: 1, min: 1, max: 5),
      ],
      bonus: 3,
    );

    test('range, mean and notation', () {
      expect(e.low, 6);
      expect(e.high, 48);
      expect(e.mean, closeTo(2 * 10.5 + 3 + 3, 1e-9));
      expect(e.notation, '2d20 + 1d5 + 3');
      expect(const DiceTerm(count: 1, min: 5, max: 20).notation, '5–20');
    });

    test('rolls stay in range and reach both ends', () {
      final rng = Random(1);
      final seen = <int>{};
      for (var i = 0; i < 20000; i++) {
        final v = e.roll(rng);
        expect(v, inInclusiveRange(e.low, e.high));
        seen.add(v);
      }
      expect(seen, containsAll([e.low, e.high]));
    });

    test('distribution of 2d6 peaks at 7', () {
      final d = Distribution.of(
        const DiceExpr(terms: [DiceTerm(count: 2, min: 1, max: 6)]),
      );
      expect(d.exact, isTrue);
      expect(d.bars.length, 11);
      expect(d.bars[5], 1); // total 7
      expect(d.bars.first, closeTo(1 / 6, 1e-9));
    });

    test('huge dice fall back to an approximation quickly', () {
      final d = Distribution.of(
        const DiceExpr(terms: [DiceTerm(count: 50, min: 1, max: 1000)]),
      );
      expect(d.exact, isFalse);
      expect(d.bars.length, Distribution.maxBars);
    });
  });

  test('preset JSON round trip', () {
    const p = Preset(
      id: 'x',
      name: 'Test',
      loop: false,
      phases: [
        FixedPhase(
          label: 'A',
          sound: 'gong',
          vibration: 'long',
          startMacros: ['m1', 'm2'],
          endMacros: ['m3'],
          seconds: 90,
        ),
        RandomPhase(
          dice: DiceExpr(
            terms: [DiceTerm(count: 3, min: 2, max: 8)],
            bonus: -1,
          ),
          unit: TimeUnit.seconds,
        ),
        MultiplyPhase(random: false, factor: 1.5),
      ],
    );
    final back = Preset.fromJson(p.toJson());
    expect(back.toJson(), p.toJson());
    expect(back.phases[0].sound, 'gong');
    expect(back.phases[1].sound, isNull);
    expect(back.phases[0].vibration, 'long');
    expect(back.phases[1].vibration, isNull);
    expect(back.phases[0].startMacros, ['m1', 'm2']);
    expect(back.phases[0].endMacros, ['m3']);
    expect(back.phases[1].startMacros, isEmpty);
    // A phase from before start and end lists keeps its macro at the start.
    final old = Phase.fromJson({'label': 'A', 'macro': 'm1', 'seconds': 60});
    expect(old.startMacros, ['m1']);
    expect(old.endMacros, isEmpty);
  });

  group('TimerRun', () {
    late DateTime now;
    DateTime clock() => now;

    setUp(() => now = DateTime(2026));

    test('multiply uses the previous phase length', () {
      const p = Preset(
        id: 'p',
        name: 'p',
        loop: false,
        phases: [
          RandomPhase(
            dice: DiceExpr(terms: [DiceTerm(count: 1, min: 5, max: 5)]),
          ),
          MultiplyPhase(
            random: true,
            dice: DiceExpr(terms: [DiceTerm(count: 1, min: 3, max: 3)]),
          ),
        ],
      );
      final run = TimerRun(p, clock: clock)..start();
      expect(run.current!.seconds, 300);
      now = now.add(const Duration(minutes: 5));
      expect(run.tick(), 1);
      expect(run.lastEndedIndex, 0);
      expect(run.current!.index, 1);
      expect(run.current!.seconds, 900);
      now = now.add(const Duration(minutes: 15));
      run.tick();
      expect(run.finished, isTrue);
    });

    test('loops and catches up after sleep, keeping exact timing', () {
      const p = Preset(
        id: 'p',
        name: 'p',
        loop: true,
        phases: [FixedPhase(seconds: 60), FixedPhase(seconds: 30)],
      );
      final run = TimerRun(p, clock: clock)..start();
      now = now.add(const Duration(seconds: 60 + 30 + 60 + 10));
      expect(run.tick(), 3);
      expect(run.round, 2);
      expect(run.current!.index, 1);
      expect(run.remaining, const Duration(seconds: 20));
    });

    test('pause freezes remaining time', () {
      const p = Preset(id: 'p', name: 'p', phases: [FixedPhase(seconds: 100)]);
      final run = TimerRun(p, clock: clock)..start();
      now = now.add(const Duration(seconds: 40));
      run.pause();
      expect(run.lastEndedIndex, isNull);
      now = now.add(const Duration(hours: 1));
      expect(run.tick(), 0);
      expect(run.remaining, const Duration(seconds: 60));
      run.resume();
      now = now.add(const Duration(seconds: 60));
      expect(run.tick(), 1);
    });

    test('skip records the skipped phase for its sound', () {
      const p = Preset(
        id: 'p',
        name: 'p',
        loop: true,
        phases: [FixedPhase(seconds: 60), FixedPhase(seconds: 30)],
      );
      final run = TimerRun(p, clock: clock)..start();
      run.skip();
      expect(run.lastEndedIndex, 0);
      expect(run.current!.index, 1);
      run.skip();
      expect(run.lastEndedIndex, 1);
      expect(run.round, 2);
    });

    test('zero-length phases never spin forever', () {
      const p = Preset(
        id: 'p',
        name: 'p',
        loop: true,
        phases: [
          RandomPhase(
            dice: DiceExpr(terms: [DiceTerm(count: 1, min: 0, max: 0)]),
          ),
        ],
      );
      final run = TimerRun(p, clock: clock)..start();
      expect(run.current!.seconds, 1);
    });
  });

  test('formats', () {
    expect(formatClock(const Duration(minutes: 5, seconds: 9)), '0:05:09');
    expect(formatTotal(45), '45s');
    expect(formatTotal(90), '1m 30s');
    expect(formatTotal(2 * 3600 + 42 * 60), '2h 42m');
    expect(formatRange(60, 1200), '1m – 20m');
    expect(formatHms(3930), '1h 5m 30s');
    expect(formatHms(7230), '2h 30s');
    expect(formatRange(6, 585), '6s – 9m 45s');
    expect(formatRange(7200, 7200), '2h – 2h');
  });

  test('new-phase notice: duration, counters and the next phase', () {
    const loop = Preset(
      id: 'p',
      name: 'p',
      loop: true,
      phases: [
        FixedPhase(label: 'Focus', seconds: 252),
        FixedPhase(label: 'Rest', seconds: 60),
      ],
    );
    final run = TimerRun(loop)..start();
    expect(phaseNotice(run), '4m 12s · Phase 1 of 2 · Round 1\nNext: Rest');
    run.skip();
    expect(phaseNotice(run), '1m · Phase 2 of 2 · Round 1\nNext: Focus');

    const once = Preset(
      id: 'q',
      name: 'q',
      loop: false,
      phases: [FixedPhase(seconds: 30)],
    );
    expect(
      phaseNotice(TimerRun(once)..start()),
      '30s · Phase 1 of 1\nLast phase',
    );
  });
}
