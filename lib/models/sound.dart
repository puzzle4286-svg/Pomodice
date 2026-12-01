// Sounds the user can pick: the built-in ones plus files they added.

import 'preset.dart';

/// A sound file the user added, with their own name for it. The file is
/// kept in the app's own folder under [file].
class CustomSound {
  const CustomSound({
    required this.id,
    required this.label,
    required this.file,
  });

  /// `custom-<microseconds>`; what phases and settings store.
  final String id;
  final String label;

  /// File name inside the app's sound folder, e.g. "custom-123.mp3".
  final String file;

  static const idPrefix = 'custom-';

  static String newId() => '$idPrefix${DateTime.now().microsecondsSinceEpoch}';

  CustomSound copyWith({String? label}) =>
      CustomSound(id: id, label: label ?? this.label, file: file);

  Map<String, dynamic> toJson() => {'id': id, 'label': label, 'file': file};

  static CustomSound? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], label = j['label'], file = j['file'];
    if (id is! String || label is! String || file is! String) return null;
    // Only plain names inside the sound folder.
    if (file.contains('/') || file.contains(r'\') || file.startsWith('.')) {
      return null;
    }
    return CustomSound(id: id, label: label, file: file);
  }
}

/// One choice in a sound list: built-in or custom.
class SoundOption {
  const SoundOption.builtIn(AlertSound this.builtIn) : custom = null;
  const SoundOption.custom(CustomSound this.custom) : builtIn = null;

  final AlertSound? builtIn;
  final CustomSound? custom;

  String get id => builtIn?.name ?? custom!.id;
  String get label => builtIn?.label ?? custom!.label;
  bool get isNone => builtIn == AlertSound.none;
}

/// A vibration the user recorded, with their own name for it.
class CustomVibration {
  const CustomVibration({
    required this.id,
    required this.label,
    required this.pattern,
  });

  /// `custom-<microseconds>`; what phases and settings store.
  final String id;
  final String label;

  /// Off/on milliseconds, starting with a pause (like [AlertVibration]).
  final List<int> pattern;

  /// Longest a recorded vibration may run, pauses included.
  static const maxMs = 5000;

  static String newId() => CustomSound.newId();

  CustomVibration copyWith({String? label}) =>
      CustomVibration(id: id, label: label ?? this.label, pattern: pattern);

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'pattern': pattern,
  };

  static CustomVibration? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], label = j['label'], pattern = j['pattern'];
    if (id is! String || label is! String || pattern is! List) return null;
    final ms = [
      for (final p in pattern)
        if (p is num) p.toInt().clamp(0, maxMs),
    ];
    if (ms.length < 2) return null;
    return CustomVibration(id: id, label: label, pattern: clampPattern(ms));
  }

  /// Cuts [pattern] so it runs [maxMs] at most.
  static List<int> clampPattern(List<int> pattern) {
    final out = <int>[];
    var left = maxMs;
    for (final p in pattern) {
      if (left <= 0) break;
      final v = p.clamp(0, left);
      out.add(v);
      left -= v;
    }
    return out;
  }
}

/// One choice in a vibration list: built-in or recorded.
class VibrationOption {
  const VibrationOption.builtIn(AlertVibration this.builtIn) : custom = null;
  const VibrationOption.custom(CustomVibration this.custom) : builtIn = null;

  final AlertVibration? builtIn;
  final CustomVibration? custom;

  String get id => builtIn?.name ?? custom!.id;
  String get label => builtIn?.label ?? custom!.label;
  List<int> get pattern => builtIn?.pattern ?? custom!.pattern;
  bool get isNone => builtIn == AlertVibration.none;
}
