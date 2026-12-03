import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/data/backup.dart';
import 'package:pomodice/data/preset_store.dart';
import 'package:pomodice/models/macro.dart';
import 'package:pomodice/models/preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('backup round trip restores timers and settings', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs)..alertSound = 'gong';
    final store = PresetStore(prefs);
    final original = store.presets;

    final bytes = BackupData(
      createdAt: DateTime(2026, 11, 30, 9, 5),
      presets: original,
      settings: settings.toBackup(),
    ).encode();

    // Change everything, then restore.
    await store.replaceAll([]);
    settings.alertSound = 'bell';
    settings.soundTiming = AlertTiming.off;

    final data = BackupData.parse(bytes);
    expect(data.createdAt, DateTime(2026, 11, 30, 9, 5));
    await store.replaceAll(data.presets);
    await settings.restoreBackup(data.settings);

    expect(
      [for (final p in store.presets) jsonEncode(p.toJson())],
      [for (final p in original) jsonEncode(p.toJson())],
    );
    expect(settings.alertSound, 'gong');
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

  test('a phone backup restored on a computer keeps its own macros', () async {
    // The phone: one automation macro on the Action phase.
    SharedPreferences.setMockInitialValues({});
    final phonePrefs = await SharedPreferences.getInstance();
    final phone = AppSettings(phonePrefs)
      ..addMacro(const Macro(id: 'phone', macroName: 'Focus on'));
    const action = FixedPhase(label: 'Action', startMacros: ['phone']);
    const timer = Preset(id: 't', name: 'Study', steps: [action]);
    final bytes = BackupData(
      createdAt: DateTime(2026, 12, 3),
      presets: const [timer],
      settings: phone.toBackup(),
    ).encode();

    // The computer: a Command macro on the same timer, kept on top.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pc = AppSettings(prefs)
      ..addMacro(
        const Macro(id: 'dnd', kind: MacroKind.command, command: 'true'),
      )
      ..alwaysOnTop = true;
    final current = [
      timer.copyWith(
        steps: const [
          PhaseGroup(
            steps: [
              FixedPhase(label: 'Action', endMacros: ['dnd']),
            ],
          ),
        ],
      ),
    ];

    final data = BackupData.parse(bytes);
    final kept = await pc.restoreBackup(
      data.settings,
      keepMacro: (m) => m.kind == MacroKind.command,
    );
    final restored = keepMacroLinks(data.presets, current, kept);

    expect(kept, {'dnd'});
    expect([for (final m in pc.macros) m.id], ['phone', 'dnd']);
    expect(pc.alwaysOnTop, isTrue);
    final p = restored.single.phases.single;
    expect(p.startMacros, ['phone']);
    expect(p.endMacros, ['dnd']);
  });

  test('timers with an endless group count as endless', () {
    final presets = PresetStore.examplePresets();
    expect([for (final p in presets) p.endless], [true, true]);
    expect(presets.first.repeat, 1);
    expect(
      const Preset(
        id: 'x',
        name: 'x',
        repeat: 2,
        steps: [
          PhaseGroup(steps: [PhaseGroup(repeat: 3)]),
        ],
      ).endless,
      isFalse,
    );
  });
}
