// Presets saved as one JSON list in shared preferences (small data,
// works on every platform).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset.dart';

class PresetStore extends ChangeNotifier {
  PresetStore(this._prefs) {
    _load();
  }

  static const _key = 'presets';
  final SharedPreferences _prefs;
  List<Preset> _presets = [];

  List<Preset> get presets => List.unmodifiable(_presets);

  /// Replaces every preset, e.g. from a backup.
  Future<void> replaceAll(List<Preset> presets) {
    _presets = List.of(presets);
    notifyListeners();
    return _save();
  }

  void _load() {
    final raw = _prefs.getString(_key);
    if (raw == null) {
      _presets = examplePresets();
      _save();
      return;
    }
    try {
      _presets = [
        for (final p in jsonDecode(raw) as List)
          Preset.fromJson(Map<String, dynamic>.from(p as Map)),
      ];
    } catch (e) {
      debugPrint('Could not read presets: $e');
      _presets = [];
    }
  }

  Future<void> _save() => _prefs.setString(
    _key,
    jsonEncode([for (final p in _presets) p.toJson()]),
  );

  Future<void> upsert(Preset p) {
    final i = _presets.indexWhere((e) => e.id == p.id);
    if (i < 0) {
      _presets.add(p);
    } else {
      _presets[i] = p;
    }
    notifyListeners();
    return _save();
  }

  Future<void> delete(String id) {
    _presets.removeWhere((e) => e.id == id);
    notifyListeners();
    return _save();
  }

  /// Puts [p] back at [index] (undo after delete).
  Future<void> insert(int index, Preset p) {
    _presets.insert(index.clamp(0, _presets.length), p);
    notifyListeners();
    return _save();
  }

  Future<void> duplicate(Preset p) {
    final i = _presets.indexWhere((e) => e.id == p.id);
    _presets.insert(
      i + 1,
      p.copyWith(id: Preset.newId(), name: '${p.name} copy'),
    );
    notifyListeners();
    return _save();
  }

  /// [newIndex] is already adjusted (ReorderableListView.onReorderItem).
  Future<void> reorder(int oldIndex, int newIndex) {
    final p = _presets.removeAt(oldIndex);
    _presets.insert(newIndex, p);
    notifyListeners();
    return _save();
  }

  /// The timers a fresh install starts with.
  static List<Preset> examplePresets() => [
    Preset(
      id: Preset.newId(),
      name: 'Showcase Timer',
      color: 0xFFE53935,
      repeat: 1,
      steps: const [
        FixedPhase(label: 'Fixed Duration', seconds: 30),
        PhaseGroup(
          label: 'Group',
          repeat: 0,
          steps: [
            FixedPhase(label: 'Fixed Duration', seconds: 60),
            PhaseGroup(
              label: 'Subgroup',
              repeat: 2,
              steps: [
                RandomPhase(
                  label: 'Random Duration',
                  dice: DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 20)]),
                  unit: TimeUnit.minutes,
                ),
                MultiplyPhase(label: 'Multiplier Duration', factor: 0.5),
              ],
            ),
          ],
        ),
        RandomPhase(
          label: 'Random Duration',
          sound: 'beep',
          vibration: 'single',
          dice: DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 20)]),
          unit: TimeUnit.seconds,
        ),
        MultiplyPhase(
          label: 'Multiply Duration',
          sound: 'knock',
          vibration: 'heartbeat',
        ),
      ],
    ),
    Preset(
      id: Preset.newId(),
      name: 'Study Timer',
      color: 0xFF3949AB,
      repeat: 0,
      steps: const [
        FixedPhase(label: 'Preparation', sound: 'knock', seconds: 180),
        PhaseGroup(
          label: 'LOCK IN',
          repeat: 0,
          steps: [
            RandomPhase(
              label: 'Action',
              dice: DiceExpr(terms: [DiceTerm(count: 2, min: 10, max: 30)]),
              unit: TimeUnit.minutes,
            ),
            MultiplyPhase(label: 'Rest', sound: 'gong', factor: 0.25),
          ],
        ),
      ],
    ),
  ];
}
