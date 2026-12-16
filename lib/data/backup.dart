// Backup file: every preset and setting in one JSON file, so they can be
// moved to another device or kept safe. Restoring replaces everything.

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/preset.dart';

/// Identifies a Pomodice backup; never change it.
const backupFormatName = 'pomodice-backup';

/// The same format from before the app was renamed (Randoro).
const _oldFormatName = 'randoro-backup';

/// Version of the file layout. Raise it only for changes older versions
/// of the app can't read.
const backupFormatVersion = 1;

/// The file can't be used. [message] is shown to the user.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => 'BackupFormatException: $message';
}

class BackupData {
  const BackupData({
    required this.createdAt,
    required this.presets,
    required this.settings,
    this.soundFiles = const {},
  });

  final DateTime createdAt;
  final List<Preset> presets;

  /// Stored setting values: strings and booleans.
  final Map<String, Object> settings;

  /// Custom sound files by name, stored as base64. Older backups have none.
  final Map<String, Uint8List> soundFiles;

  Uint8List encode() => utf8.encode(
    const JsonEncoder.withIndent('  ').convert({
      'format': backupFormatName,
      'version': backupFormatVersion,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'presets': [for (final p in presets) p.toJson()],
      'settings': settings,
      if (soundFiles.isNotEmpty)
        'soundFiles': {
          for (final MapEntry(:key, :value) in soundFiles.entries)
            key: base64Encode(value),
        },
    }),
  );

  /// Reads and checks a backup file. Throws [BackupFormatException].
  static BackupData parse(Uint8List bytes) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupFormatException('This is not a JSON file.');
    }
    if (j is! Map ||
        (j['format'] != backupFormatName && j['format'] != _oldFormatName)) {
      throw const BackupFormatException('This is not a Pomodice backup.');
    }
    final version = j['version'];
    if (version is! int || version > backupFormatVersion) {
      throw const BackupFormatException(
        'This backup was made by a newer version of Pomodice. Update the app '
        'and try again.',
      );
    }
    final rawPresets = j['presets'];
    if (rawPresets is! List) {
      throw const BackupFormatException('The backup has no timers.');
    }
    final List<Preset> presets;
    try {
      presets = [
        for (final p in rawPresets)
          Preset.fromJson(Map<String, dynamic>.from(p as Map)),
      ];
    } catch (_) {
      throw const BackupFormatException(
        'Some timers in the backup are broken.',
      );
    }
    final rawSettings = j['settings'];
    final rawFiles = j['soundFiles'];
    final files = <String, Uint8List>{};
    if (rawFiles is Map) {
      for (final MapEntry(:key, :value) in rawFiles.entries) {
        // Plain names only, so a file can't land outside the sound folder.
        if (key is! String ||
            value is! String ||
            key.contains('/') ||
            key.contains(r'\') ||
            key.startsWith('.')) {
          continue;
        }
        try {
          files[key] = base64Decode(value);
        } on FormatException {
          // A broken sound is skipped; the rest still restores.
        }
      }
    }
    return BackupData(
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      presets: presets,
      settings: {
        if (rawSettings is Map)
          for (final MapEntry(:key, :value) in rawSettings.entries)
            if (key is String && (value is String || value is bool))
              key: value as Object,
      },
      soundFiles: files,
    );
  }
}

/// [restored] timers, keeping the links to [keep] macros (this device's
/// own, which the backup doesn't have) that the [current] timer with the
/// same id had on the phase at the same place. So a timer set up on the
/// phone and copied here again keeps the computer's macros, and the other
/// way round.
List<Preset> keepMacroLinks(
  List<Preset> restored,
  List<Preset> current,
  Set<String> keep,
) {
  if (keep.isEmpty) return restored;
  final byId = {for (final p in current) p.id: p};
  return [
    for (final p in restored)
      if (byId[p.id] case final old?)
        p.copyWith(
          steps: mapPhases(p.steps, (i, phase) {
            final before = old.phases;
            if (i >= before.length) return phase;
            List<String> add(List<String> now, List<String> was) => [
              ...now,
              for (final id in was)
                if (keep.contains(id) && !now.contains(id)) id,
            ];
            return phase.withMacros(
              startMacros: add(phase.startMacros, before[i].startMacros),
              endMacros: add(phase.endMacros, before[i].endMacros),
            );
          }),
        )
      else
        p,
  ];
}

/// [restored] timers, keeping this device's blocked apps ([platform])
/// from the [current] timer with the same id, on the phase or group at the
/// same place, where the backup has none of this device's there. So a
/// backup from the phone keeps the computer's blocked apps, and the other
/// way round.
List<Preset> keepBlockedApps(
  List<Preset> restored,
  List<Preset> current,
  String? platform,
) {
  if (platform == null) return restored;
  final byId = {for (final p in current) p.id: p};
  List<BlockedApp> merge(List<BlockedApp> now, List<BlockedApp> was) =>
      now.any((a) => a.platform == platform)
      ? now
      : [
          ...now,
          for (final a in was)
            if (a.platform == platform) a,
        ];
  List<TimerStep> walk(List<TimerStep> now, List<TimerStep> was) => [
    for (var i = 0; i < now.length; i++)
      switch ((now[i], i < was.length ? was[i] : null)) {
        (final PhaseGroup g, final PhaseGroup old) => g.copyWith(
          blockedApps: merge(g.blockedApps, old.blockedApps),
          steps: walk(g.steps, old.steps),
        ),
        (final Phase p, final Phase old) => p.withBlockedApps(
          merge(p.blockedApps, old.blockedApps),
        ),
        (final s, _) => s,
      },
  ];
  return [
    for (final p in restored)
      if (byId[p.id] case final old?)
        p.copyWith(steps: walk(p.steps, old.steps))
      else
        p,
  ];
}

/// "pomodice-backup-2026-11-30.json"
String backupFileName(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'pomodice-backup-${now.year}-${two(now.month)}-${two(now.day)}.json';
}

/// Where backups are saved and which file is restored. An interface so
/// widget tests can run without the system dialogs.
abstract interface class BackupFiles {
  /// Asks where to save [bytes]. Returns where it went, or null if cancelled.
  Future<String?> save({required String fileName, required Uint8List bytes});

  /// Asks for a JSON file and returns it, or null if cancelled.
  Future<Uint8List?> pickJson();
}

/// The phone's or desktop's own file dialogs.
class SystemBackupFiles implements BackupFiles {
  const SystemBackupFiles();

  @override
  Future<String?> save({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : fileName;
  }

  @override
  Future<Uint8List?> pickJson() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    return file?.readAsBytes();
  }
}

/// Replaced in tests.
BackupFiles backupFiles = const SystemBackupFiles();
