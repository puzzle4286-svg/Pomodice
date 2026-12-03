// Where custom sound files live: a "sounds" folder in the app's own
// storage. Files are copied there when added, so they keep working if the
// original is moved or deleted.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A file the user picked: its name (for a suggested label) and contents.
typedef PickedSound = ({String name, Uint8List bytes});

/// Audio files the desktop sound dialog offers (GStreamer, Core Audio
/// and Media Foundation all play these).
const desktopSoundExtensions = [
  'wav',
  'mp3',
  'ogg',
  'oga',
  'opus',
  'flac',
  'm4a',
  'aac',
  'aiff',
  'aif',
];

/// An interface so widget tests can run without dialogs or a disk.
abstract interface class SoundFiles {
  /// Asks for an audio file. Null if cancelled.
  Future<PickedSound?> pick();

  Future<void> write(String file, Uint8List bytes);

  /// Null if the file is missing.
  Future<Uint8List?> read(String file);

  Future<void> delete(String file);

  /// Full path for playing [file], or null if it is missing.
  Future<String?> path(String file);
}

class SystemSoundFiles implements SoundFiles {
  const SystemSoundFiles();

  static Directory? _dir;

  Future<Directory> _folder() async {
    final d = _dir ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/sounds',
    );
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  Future<File> _file(String name) async =>
      File('${(await _folder()).path}/$name');

  @override
  Future<PickedSound?> pick() async {
    // Phones filter by type. Desktop dialogs filter by name, case
    // sensitively, and the plugin's audio list misses FLAC, M4A, Opus
    // and capital extensions, so they list these themselves.
    final f =
        defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS
        ? await FilePicker.pickFile(type: FileType.audio)
        : await FilePicker.pickFile(
            dialogTitle: 'Add sound',
            type: FileType.custom,
            allowedExtensions: [
              for (final e in desktopSoundExtensions) ...[e, e.toUpperCase()],
            ],
          );
    if (f == null) return null;
    return (name: f.name, bytes: await f.readAsBytes());
  }

  @override
  Future<void> write(String file, Uint8List bytes) async =>
      (await _file(file)).writeAsBytes(bytes, flush: true);

  @override
  Future<Uint8List?> read(String file) async {
    final f = await _file(file);
    return f.existsSync() ? f.readAsBytes() : null;
  }

  @override
  Future<void> delete(String file) async {
    final f = await _file(file);
    if (f.existsSync()) await f.delete();
  }

  @override
  Future<String?> path(String file) async {
    final f = await _file(file);
    return f.existsSync() ? f.path : null;
  }
}

/// Replaced in tests.
SoundFiles soundFiles = const SystemSoundFiles();
