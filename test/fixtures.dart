// The example timers the tests were written against (Random focus, Dice
// drill), so tests don't depend on what a fresh install ships with.

import 'dart:convert';
import 'dart:typed_data';

import 'package:pomodice/data/sound_files.dart';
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

/// Custom sound files kept in memory; [next] is what the file dialog
/// "picks".
class MemorySoundFiles implements SoundFiles {
  final files = <String, Uint8List>{};
  PickedSound? next;

  @override
  Future<PickedSound?> pick() async => next;

  @override
  Future<void> write(String file, Uint8List bytes) async =>
      files[file] = bytes;

  @override
  Future<Uint8List?> read(String file) async => files[file];

  @override
  Future<void> delete(String file) async => files.remove(file);

  @override
  Future<String?> path(String file) async =>
      files.containsKey(file) ? '/memory/$file' : null;
}
