// Where custom sound files live: a "sounds" folder in the app's own
// storage. Files are copied there when added, so they keep working if the
// original is moved or deleted.

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

/// A file the user picked: its name (for a suggested label) and contents.
typedef PickedSound = ({String name, Uint8List bytes});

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
    final f = await FilePicker.pickFile(type: FileType.audio);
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
