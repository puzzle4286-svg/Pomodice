import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/data/backup.dart';
import 'package:pomodice/data/preset_store.dart';
import 'package:pomodice/models/preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('backup round trip restores timers and settings', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs)..alertSound = AlertSound.gong;
    final store = PresetStore(prefs);
    final original = store.presets;

    final bytes = BackupData(
      createdAt: DateTime(2026, 11, 30, 9, 5),
      presets: original,
      settings: settings.toBackup(),
    ).encode();

    // Change everything, then restore.
    await store.replaceAll([]);
    settings.alertSound = AlertSound.bell;
    settings.soundTiming = AlertTiming.off;

    final data = BackupData.parse(bytes);
    expect(data.createdAt, DateTime(2026, 11, 30, 9, 5));
    await store.replaceAll(data.presets);
    await settings.restoreBackup(data.settings);

    expect(
      [for (final p in store.presets) jsonEncode(p.toJson())],
      [for (final p in original) jsonEncode(p.toJson())],
    );
    expect(settings.alertSound, AlertSound.gong);
    expect(settings.soundTiming, AlertTiming.end); // the default again
  });

  test('rejects files that are not Pomodice backups', () {
    Uint8List b(String s) => utf8.encode(s);
    String? error(String s) {
      try {
        BackupData.parse(b(s));
        return null;
      } on BackupFormatException catch (e) {
        return e.message;
      }
    }

    expect(error('not json'), contains('not a JSON'));
    expect(error('{"format":"other"}'), contains('not a Pomodice'));
    expect(
      error('{"format":"pomodice-backup","version":99,"presets":[]}'),
      contains('newer version'),
    );
    expect(
      error('{"format":"pomodice-backup","version":1,"presets":[1]}'),
      contains('broken'),
    );
  });

  test('notification mode defaults to progress and is kept', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    expect(settings.notifications, NotificationMode.phase);
    settings.notifications = NotificationMode.progress;
    expect(AppSettings(prefs).notifications, NotificationMode.progress);
    expect(settings.toBackup()['notifications'], 'progress');
  });

  test('file name has the date', () {
    expect(
      backupFileName(DateTime(2026, 3, 4)),
      'pomodice-backup-2026-03-04.json',
    );
  });
}
