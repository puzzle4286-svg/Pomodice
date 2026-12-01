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

  static String newId() =>
      '$idPrefix${DateTime.now().microsecondsSinceEpoch}';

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
