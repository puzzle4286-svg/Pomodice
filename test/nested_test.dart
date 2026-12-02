import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/engine/run_controller.dart';
import 'package:pomodice/engine/timer_run.dart';
import 'package:pomodice/models/dice.dart';
import 'package:pomodice/models/preset.dart';

void main() {
  late DateTime now;
  DateTime clock() => now;
  setUp(() => now = DateTime(2026));

  // Focus/Short break 3×, then Long break; the whole timer twice.
  const pomodoro = Preset(
    id: 'p',
    name: 'p',
    repeat: 2,
    steps: [
      PhaseGroup(
        label: 'Pomodoro',
        repeat: 3,
        steps: [
          FixedPhase(label: 'Focus', seconds: 25),
          FixedPhase(label: 'Short', seconds: 5),
        ],
      ),
      FixedPhase(label: 'Long', seconds: 20),
    ],
  );

  List<String> walk(TimerRun run, int n) => [
    for (var i = 0; i < n && !run.finished; i++)
      () {
        final s =
            '${phaseTitle(run)} ${groupText(run) ?? '-'} ${phaseCountText(run)} '
            '${roundText(run) ?? '-'} '
            'T${run.round}';
        run.skip();
        return s;
      }(),
  ];

  test('runs groups their rounds, then the timer its rounds', () {
    final run = TimerRun(pomodoro, clock: clock)..start();
    final steps = walk(run, 100);
    expect(steps, [
      for (var t = 1; t <= 2; t++) ...[
        for (var g = 1; g <= 3; g++) ...[
          'Focus Pomodoro Phase 1 of 2 Round $g of 3 T$t',
          'Short Pomodoro Phase 2 of 2 Round $g of 3 T$t',
        ],
        'Long - Phase 2 of 2 Round $t of 2 T$t',
      ],
    ]);
    expect(run.finished, isTrue);
  });

  test('indexes point into the flattened phases', () {
    final run = TimerRun(pomodoro, clock: clock)..start();
    final names = <String>[];
    for (var i = 0; i < 7; i++) {
      names.add(pomodoro.phases[run.current!.index].label);
      run.skip();
    }
    expect(names, [
      'Focus',
      'Short',
      'Focus',
      'Short',
      'Focus',
      'Short',
      'Long',
    ]);
  });

  test('upcoming looks across groups and stops at the end', () {
    final run = TimerRun(pomodoro, clock: clock)..start();
    for (var i = 0; i < 5; i++) {
      run.skip();
    }
    // At the third Short: then Long, then the second timer round.
    expect(upcomingPhases(run), [2, 0, 1]);
    for (var i = 0; i < 6; i++) {
      run.skip();
    }
    // Second round's Long-before-last: Short, Long, end.
    expect(
      [for (final i in upcomingPhases(run)) pomodoro.phases[i].label],
      ['Short', 'Long'],
    );
  });

  test('nested groups, an empty group is skipped', () {
    const p = Preset(
      id: 'p',
      name: 'p',
      repeat: 1,
      steps: [
        PhaseGroup(
          repeat: 2,
          steps: [
            PhaseGroup(steps: []),
            PhaseGroup(repeat: 2, steps: [FixedPhase(label: 'A', seconds: 1)]),
            FixedPhase(label: 'B', seconds: 1),
          ],
        ),
      ],
    );
    final run = TimerRun(p, clock: clock)..start();
    expect(walk(run, 20), [
      'A Group Phase 1 of 1 Round 1 of 2 T1',
      'A Group Phase 1 of 1 Round 2 of 2 T1',
      'B Group Phase 3 of 3 Round 1 of 2 T1',
      'A Group Phase 1 of 1 Round 1 of 2 T1',
      'A Group Phase 1 of 1 Round 2 of 2 T1',
      'B Group Phase 3 of 3 Round 2 of 2 T1',
    ]);
  });

  test('endless shows the round without a limit; once shows none', () {
    final loop = TimerRun(
      const Preset(id: 'p', name: 'p', steps: [FixedPhase(seconds: 1)]),
      clock: clock,
    )..start();
    expect(roundText(loop), 'Round 1');
    loop.skip();
    expect(roundText(loop), 'Round 2');
    final once = TimerRun(
      const Preset(
        id: 'p',
        name: 'p',
        repeat: 1,
        steps: [FixedPhase(seconds: 1)],
      ),
      clock: clock,
    )..start();
    expect(roundText(once), isNull);
  });

  test('a timer of only empty groups is finished at once', () {
    final run = TimerRun(
      const Preset(
        id: 'p',
        name: 'p',
        steps: [PhaseGroup(steps: [])],
      ),
      clock: clock,
    )..start();
    expect(run.finished, isTrue);
  });

  test('ranges count every round', () {
    final r = presetRanges(pomodoro);
    // (25 + 5) × 3 + 20 = 110 per timer round, twice.
    expect((r.low, r.high), (220, 220));
    expect(r.steps[pomodoro.steps[0]], (low: 90, high: 90));
    expect(r.phases.map((x) => x.low), [25, 5, 20]);
  });

  test('groups survive JSON, and old loop flags still read', () {
    final back = Preset.fromJson(pomodoro.toJson());
    expect(back.repeat, 2);
    final g = back.steps[0] as PhaseGroup;
    expect((g.label, g.repeat, g.steps.length), ('Pomodoro', 3, 2));
    expect(back.phases.map((p) => p.label), ['Focus', 'Short', 'Long']);
    expect(Preset.fromJson({'id': 'a', 'loop': true}).repeat, 0);
    expect(Preset.fromJson({'id': 'a', 'loop': false}).repeat, 1);
    expect(pomodoro.toJson()['loop'], isTrue);
  });

  test('an endless group never lets the timer move on', () {
    const p = Preset(
      id: 'p',
      name: 'p',
      repeat: 1,
      steps: [
        PhaseGroup(
          label: 'Loop',
          repeat: 0,
          steps: [FixedPhase(label: 'A', seconds: 10)],
        ),
        FixedPhase(label: 'Never', seconds: 5),
      ],
    );
    final run = TimerRun(p, clock: clock)..start();
    for (var i = 0; i < 50; i++) {
      run.skip();
    }
    expect(run.finished, isFalse);
    expect(phaseTitle(run), 'A');
    expect(roundText(run), 'Round 51');
    expect(groupText(run), 'Loop');
    expect(upcomingPhases(run), [0, 0, 0]);
    final r = presetRanges(p);
    expect(r.endless, isTrue);
    expect(r.steps[p.steps[0]], (low: 10, high: 10));
    expect(PhaseGroup.fromJson({'kind': 'group', 'repeat': -3}).repeat, 0);
  });
}
