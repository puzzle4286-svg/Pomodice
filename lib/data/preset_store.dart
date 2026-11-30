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
      name: 'Pomodice',
      color: 0xFFE53935,
      loop: true,
      phases: const [
        FixedPhase(label: 'Fixed Duration', seconds: 30),
        RandomPhase(
          label: 'Random Duration',
          sound: AlertSound.beep,
          vibration: AlertVibration.single,
          dice: DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 20)]),
          unit: TimeUnit.seconds,
        ),
        MultiplyPhase(
          label: 'Multiply Duration',
          sound: AlertSound.knock,
          vibration: AlertVibration.heartbeat,
        ),
      ],
    ),
    Preset(
      id: Preset.newId(),
      name: 'Study Timer',
      color: 0xFF3949AB,
      loop: true,
      phases: const [
        FixedPhase(label: 'Active', seconds: 2700),
        FixedPhase(label: 'Rest', sound: AlertSound.gong, seconds: 900),
      ],
    ),
  ];
}
