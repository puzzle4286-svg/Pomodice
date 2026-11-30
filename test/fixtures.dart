// The example timers the tests were written against (Random focus, Dice
// drill), so tests don't depend on what a fresh install ships with.

import 'dart:convert';

import 'package:pomodice/models/preset.dart';

/// Shared-preferences value for these timers.
String legacyPresetsJson() =>
    jsonEncode([for (final p in legacyExamples()) p.toJson()]);

List<Preset> legacyExamples() => [
  Preset(
    id: Preset.newId(),
    name: 'Random focus',
    color: 0xFF1E88E5,
    loop: true,
    phases: const [
      RandomPhase(
        label: 'Focus',
        dice: DiceExpr(terms: [DiceTerm(count: 1, min: 15, max: 30)]),
      ),
      FixedPhase(label: 'Break', seconds: 300),
    ],
  ),
  Preset(
    id: Preset.newId(),
    name: 'Dice drill',
    color: 0xFFF4511E,
    loop: false,
    phases: const [
      RandomPhase(
        label: 'Warm up',
        dice: DiceExpr(
          terms: [
            DiceTerm(count: 2, min: 1, max: 20),
            DiceTerm(count: 1, min: 1, max: 5),
          ],
        ),
        unit: TimeUnit.seconds,
      ),
      MultiplyPhase(
        label: 'Hold',
        random: true,
        dice: DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 12)]),
      ),
    ],
  ),
];
