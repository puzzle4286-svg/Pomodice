import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/data/backup.dart';
import 'package:pomodice/data/sound_files.dart';
import 'package:pomodice/models/preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

void main() {
  late MemorySoundFiles files;
  late SharedPreferences prefs;

  setUp(() async {
    files = MemorySoundFiles();
    soundFiles = files;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  List<String> ids(AppSettings s) => [for (final o in s.sounds) o.id];

  test('custom sounds are added, ordered, renamed and kept', () async {
    final s = AppSettings(prefs);
    final added = await s.addSound(
      label: 'Birds',
      fileName: 'My Birds.MP3',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    expect(added.file, endsWith('.mp3'));
    expect(files.files[added.file], [1, 2, 3]);
    expect(ids(s), [...AlertSound.sounds.map((e) => e.name), added.id]);

    s.soundOrder = [added.id, 'gong'];
    expect(ids(s).take(3), [added.id, 'gong', 'chime']);

    s.renameSound(added.id, 'Robin');
    final again = AppSettings(prefs);
    expect(again.sounds.first.label, 'Robin');
    expect(again.soundFor(added.id).label, 'Robin');
  });

  test('deleting a sound falls back to the default', () async {
    final s = AppSettings(prefs);
    final a = await s.addSound(
      label: 'A',
      fileName: 'a.wav',
      bytes: Uint8List(1),
    );
    s.alertSound = a.id;
    expect(s.soundFor(null).id, a.id);
    await s.deleteSound(a.id);
    expect(files.files, isEmpty);
    expect(s.alertSound, 'chime');
    // A phase still pointing at it plays the global sound.
    expect(s.soundFor(a.id).id, 'chime');
    expect(s.soundById(a.id), isNull);
  });

  test('vibration order is saved; unknown names are ignored', () {
    final s = AppSettings(prefs);
    expect(s.vibrations.first, AlertVibration.single);
    s.vibrationOrder = [AlertVibration.heartbeat, AlertVibration.long];
    expect(AppSettings(prefs).vibrations, [
      AlertVibration.heartbeat,
      AlertVibration.long,
      AlertVibration.single,
      AlertVibration.double,
      AlertVibration.triple,
    ]);
    prefs.setString('vibrationOrder', 'not json');
    expect(AppSettings(prefs).vibrations.first, AlertVibration.single);
  });

  test('backup carries custom sounds and their order', () async {
    final s = AppSettings(prefs);
    final a = await s.addSound(
      label: 'Birds',
      fileName: 'b.ogg',
      bytes: Uint8List.fromList([9, 8]),
    );
    s.soundOrder = [a.id];
    s.alertSound = a.id;
    final bytes = BackupData(
      createdAt: DateTime(2026),
      presets: const [],
      settings: s.toBackup(),
      soundFiles: await s.soundFilesForBackup(),
    ).encode();

    await s.deleteSound(a.id);
    final other = await s.addSound(
      label: 'Other',
      fileName: 'o.wav',
      bytes: Uint8List(1),
    );

    final data = BackupData.parse(bytes);
    await s.restoreBackup(data.settings, files: data.soundFiles);
    expect(s.sounds.first.label, 'Birds');
    expect(s.alertSound, a.id);
    expect(files.files.keys, [a.file]); // Other's file is gone
    expect(s.soundById(other.id), isNull);
  });

  test('backup ignores sound files with paths', () {
    final data = BackupData.parse(
      Uint8List.fromList(
        '{"format":"pomodice-backup","version":1,"presets":[],'
                '"soundFiles":{"../x":"AQ==","ok.wav":"AQ=="}}'
            .codeUnits,
      ),
    );
    expect(data.soundFiles.keys, ['ok.wav']);
  });
}
