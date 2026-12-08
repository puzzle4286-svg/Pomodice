// App-wide settings (theme and sound), saved in shared preferences and
// read synchronously at start.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sound_files.dart';
import '../models/macro.dart';
import '../models/preset.dart';
import '../models/sound.dart';
import '../platform/window.dart';
import 'theme/house_theme.dart';

/// When the phase sound plays, or the phone vibrates.
enum AlertTiming { off, start, end }

/// What the phone's notification shows while a timer runs.
/// Off: only Android's required, collapsed "running" notice.
/// Phase: a pop-up each time a new phase starts.
/// Progress: an ongoing notification with the phase, countdown and bar.
enum NotificationMode { off, phase, progress }

/// Shape of the timer's progress bar: a rounded square (like the app icon)
/// or a circle.
enum TimerShape { rounded, circle }

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs) {
    _read();
  }

  /// Re-reads everything, e.g. after a backup was restored.
  void reload() {
    _read();
    notifyListeners();
  }

  void _read() {
    _appearance = _byName(
      AppearanceMode.values,
      _prefs.getString('appearance'),
      AppearanceMode.dark,
    );
    _accent = _byName(
      AccentPalette.values,
      _prefs.getString('accent'),
      AccentPalette.teal,
    );
    _style = _byName(AppStyle.values, _prefs.getString('style'), AppStyle.flat);
    _timerShape = _byName(
      TimerShape.values,
      _prefs.getString('timerShape'),
      TimerShape.rounded,
    );
    _minimal = _prefs.getBool('minimal') ?? false;
    _alwaysOnTop = _prefs.getBool('alwaysOnTop') ?? false;
    _discordStatus = _prefs.getBool('discordStatus') ?? false;
    _notifications = _byName(
      NotificationMode.values,
      _prefs.getString('notifications'),
      NotificationMode.phase,
    );
    _soundTiming = _readTiming(_prefs);
    _vibrateTiming = _readVibrateTiming(_prefs);
    // The global default is never None (that is per phase only).
    _customSounds = [
      for (final j in _jsonList(_prefs.getString('customSounds')))
        ?CustomSound.fromJson(j),
    ];
    _soundOrder = [
      for (final j in _jsonList(_prefs.getString('soundOrder')))
        if (j is String) j,
    ];
    _vibrationOrder = [
      for (final j in _jsonList(_prefs.getString('vibrationOrder')))
        if (j is String) j,
    ];
    _customVibrations = [
      for (final j in _jsonList(_prefs.getString('customVibrations')))
        ?CustomVibration.fromJson(j),
    ];
    _macros = [
      for (final j in _jsonList(_prefs.getString('macros'))) ?Macro.fromJson(j),
    ];
    _macroLog = [
      for (final j in _jsonList(_prefs.getString('macroLog')))
        ?MacroLogEntry.fromJson(j),
    ];
    final savedVibration = _prefs.getString('alertVibration');
    _alertVibration = vibrations.any((o) => o.id == savedVibration)
        ? savedVibration!
        : AlertVibration.double.name;
    final saved = _prefs.getString('alertSound');
    _alertSound = sounds.any((o) => o.id == saved)
        ? saved!
        : AlertSound.chime.name;
  }

  static List<Object?> _jsonList(String? raw) {
    if (raw == null) return const [];
    try {
      final j = jsonDecode(raw);
      return j is List ? j : const [];
    } on FormatException {
      return const [];
    }
  }

  final SharedPreferences _prefs;

  /// Keys saved in a backup. Older keys ('sound', 'soundAtStart',
  /// 'vibrate') are only migrated from, never backed up.
  static const backupKeys = [
    'appearance',
    'accent',
    'style',
    'timerShape',
    'soundTiming',
    'vibrateTiming',
    'alertSound',
    'alertVibration',
    'minimal',
    'notifications',
    'alwaysOnTop',
    'discordStatus',
    'customSounds',
    'customVibrations',
    'soundOrder',
    'vibrationOrder',
    'macros',
  ];

  /// Settings as they are stored, for a backup.
  Map<String, Object> toBackup() => {
    for (final k in backupKeys) k: ?_prefs.get(k),
  };

  /// Settings only one kind of device uses. A backup from the other kind
  /// doesn't have them, so they stay as they are.
  static const deviceKeys = {'alwaysOnTop', 'discordStatus'};

  /// Replaces every setting with [values] from a backup; missing ones go
  /// back to their defaults (except [deviceKeys]). Unknown names fall back
  /// the same way on read.
  ///
  /// Macros [keepMacro] accepts that the backup doesn't have (this
  /// device's own kinds, e.g. Command macros when restoring a phone's
  /// backup on a computer) are kept after the backup's. Returns their ids.
  Future<Set<String>> restoreBackup(
    Map<String, Object> values, {
    Map<String, Uint8List> files = const {},
    bool Function(Macro m)? keepMacro,
  }) async {
    final old = _customSounds;
    final restoredIds = {
      for (final j in _jsonList(values['macros'] as String?))
        if (Macro.fromJson(j) case final m?) m.id,
    };
    final keptMacros = [
      if (keepMacro != null)
        for (final m in _macros)
          if (!restoredIds.contains(m.id) && keepMacro(m)) m,
    ];
    for (final k in [...backupKeys, 'sound', 'soundAtStart', 'vibrate']) {
      if (deviceKeys.contains(k) && !values.containsKey(k)) continue;
      await _prefs.remove(k);
    }
    for (final k in backupKeys) {
      switch (values[k]) {
        case final String v:
          await _prefs.setString(k, v);
        case final bool v:
          await _prefs.setBool(k, v);
      }
    }
    if (keptMacros.isNotEmpty) {
      await _prefs.setString(
        'macros',
        jsonEncode([
          for (final j in _jsonList(_prefs.getString('macros'))) j,
          for (final m in keptMacros) m.toJson(),
        ]),
      );
    }
    for (final MapEntry(:key, :value) in files.entries) {
      await soundFiles.write(key, value);
    }
    reload();
    // Files of sounds the backup doesn't have.
    final kept = {for (final c in _customSounds) c.file};
    for (final c in old) {
      if (!kept.contains(c.file)) await soundFiles.delete(c.file);
    }
    setWindowAlwaysOnTop(_alwaysOnTop);
    return {for (final m in keptMacros) m.id};
  }

  late AppearanceMode _appearance;
  late AccentPalette _accent;
  late AppStyle _style;
  late TimerShape _timerShape;

  TimerShape get timerShape => _timerShape;

  set timerShape(TimerShape v) {
    _timerShape = v;
    _prefs.setString('timerShape', v.name);
    notifyListeners();
  }

  late bool _minimal;
  late bool _alwaysOnTop;
  late bool _discordStatus;
  late NotificationMode _notifications;
  late AlertTiming _soundTiming;
  late AlertTiming _vibrateTiming;
  late String _alertSound;
  late String _alertVibration;
  late List<CustomSound> _customSounds;
  late List<CustomVibration> _customVibrations;
  late List<Macro> _macros;

  /// Macros phases can fire, in the order they were added.
  List<Macro> get macros => List.unmodifiable(_macros);

  /// The macro with [id]; null if there is none (or it was deleted).
  Macro? macroById(String? id) {
    for (final m in _macros) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _saveMacros() => _prefs.setString(
    'macros',
    jsonEncode([for (final m in _macros) m.toJson()]),
  );

  Macro addMacro(Macro m) {
    _macros = [..._macros, m];
    _saveMacros();
    notifyListeners();
    return m;
  }

  void updateMacro(Macro macro) {
    _macros = [for (final m in _macros) m.id == macro.id ? macro : m];
    _saveMacros();
    notifyListeners();
  }

  /// Removes a macro; phases that used it fire nothing.
  void deleteMacro(String id) {
    _macros = [
      for (final m in _macros)
        if (m.id != id) m,
    ];
    _saveMacros();
    notifyListeners();
  }

  late List<MacroLogEntry> _macroLog;

  /// The last [macroLogSize] macro calls, oldest first. Not backed up.
  List<MacroLogEntry> get macroLog => List.unmodifiable(_macroLog);
  static const macroLogSize = 200;

  void logMacro(MacroLogEntry e) {
    final drop = _macroLog.length + 1 - macroLogSize;
    _macroLog = [..._macroLog.skip(drop < 0 ? 0 : drop), e];
    _prefs.setString(
      'macroLog',
      jsonEncode([for (final e in _macroLog) e.toJson()]),
    );
    notifyListeners();
  }

  void clearMacroLog() {
    _macroLog = [];
    _prefs.remove('macroLog');
    notifyListeners();
  }

  /// Ids in the user's order. Missing ones are appended in their own order.
  late List<String> _soundOrder;
  late List<String> _vibrationOrder;

  static List<T> _ordered<T>(
    List<T> items,
    String Function(T) id,
    List<String> order,
  ) {
    int rank(T t) {
      final i = order.indexOf(id(t));
      return i < 0 ? order.length : i;
    }

    // Stable: unlisted items keep their natural order after the rest.
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final r = rank(a.$2).compareTo(rank(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
    return [for (final (_, t) in indexed) t];
  }

  /// Every sound (built-in and custom, not None) in the user's order.
  List<SoundOption> get sounds => _ordered(
    [
      for (final s in AlertSound.sounds) SoundOption.builtIn(s),
      for (final c in _customSounds) SoundOption.custom(c),
    ],
    (o) => o.id,
    _soundOrder,
  );

  /// Every vibration (built-in and recorded, not None) in the user's order.
  List<VibrationOption> get vibrations => _ordered(
    [
      for (final v in AlertVibration.patterns) VibrationOption.builtIn(v),
      for (final c in _customVibrations) VibrationOption.custom(c),
    ],
    (o) => o.id,
    _vibrationOrder,
  );

  /// The vibration with [id], including None; null if there is none.
  VibrationOption? vibrationById(String? id) {
    if (id == AlertVibration.none.name) {
      return const VibrationOption.builtIn(AlertVibration.none);
    }
    for (final o in vibrations) {
      if (o.id == id) return o;
    }
    return null;
  }

  /// What a phase with vibration [id] uses: its own, else the global one.
  VibrationOption vibrationFor(String? id) =>
      vibrationById(id) ??
      vibrationById(_alertVibration) ??
      const VibrationOption.builtIn(AlertVibration.double);

  void _saveCustomVibrations() => _prefs.setString(
    'customVibrations',
    jsonEncode([for (final c in _customVibrations) c.toJson()]),
  );

  CustomVibration addVibration({
    required String label,
    required List<int> pattern,
  }) {
    final v = CustomVibration(
      id: CustomVibration.newId(),
      label: label,
      pattern: CustomVibration.clampPattern(pattern),
    );
    _customVibrations = [..._customVibrations, v];
    _saveCustomVibrations();
    notifyListeners();
    return v;
  }

  void renameVibration(String id, String label) {
    _customVibrations = [
      for (final c in _customVibrations)
        c.id == id ? c.copyWith(label: label) : c,
    ];
    _saveCustomVibrations();
    notifyListeners();
  }

  /// Removes a recorded vibration. Phases that used it, and the global
  /// choice if it was this one, go back to the default.
  void deleteVibration(String id) {
    _customVibrations = [
      for (final c in _customVibrations)
        if (c.id != id) c,
    ];
    _saveCustomVibrations();
    if (_alertVibration == id) alertVibration = AlertVibration.double.name;
    notifyListeners();
  }

  /// The sound with [id], including None; null if there is none (e.g. a
  /// custom sound that was deleted).
  SoundOption? soundById(String? id) {
    if (id == AlertSound.none.name) {
      return const SoundOption.builtIn(AlertSound.none);
    }
    for (final o in sounds) {
      if (o.id == id) return o;
    }
    return null;
  }

  /// What a phase with sound [id] plays: its own, else the global one.
  SoundOption soundFor(String? id) =>
      soundById(id) ??
      soundById(_alertSound) ??
      const SoundOption.builtIn(AlertSound.chime);

  set soundOrder(List<String> ids) {
    _soundOrder = List.of(ids);
    _prefs.setString('soundOrder', jsonEncode(_soundOrder));
    notifyListeners();
  }

  set vibrationOrder(List<String> ids) {
    _vibrationOrder = List.of(ids);
    _prefs.setString('vibrationOrder', jsonEncode(_vibrationOrder));
    notifyListeners();
  }

  void _saveCustomSounds() => _prefs.setString(
    'customSounds',
    jsonEncode([for (final c in _customSounds) c.toJson()]),
  );

  /// Copies [bytes] into the app and adds it as [label]. [fileName] is the
  /// picked file's name, for its extension.
  Future<CustomSound> addSound({
    required String label,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final id = CustomSound.newId();
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0
        ? ''
        : fileName
              .substring(dot)
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9.]'), '');
    final sound = CustomSound(id: id, label: label, file: '$id$ext');
    await soundFiles.write(sound.file, bytes);
    _customSounds = [..._customSounds, sound];
    _saveCustomSounds();
    notifyListeners();
    return sound;
  }

  void renameSound(String id, String label) {
    _customSounds = [
      for (final c in _customSounds) c.id == id ? c.copyWith(label: label) : c,
    ];
    _saveCustomSounds();
    notifyListeners();
  }

  /// Removes a custom sound and its file. Phases that used it, and the
  /// global choice if it was this one, go back to the default.
  Future<void> deleteSound(String id) async {
    final gone = _customSounds.where((c) => c.id == id).toList();
    _customSounds = [
      for (final c in _customSounds)
        if (c.id != id) c,
    ];
    _saveCustomSounds();
    if (_alertSound == id) alertSound = AlertSound.chime.name;
    notifyListeners();
    for (final c in gone) {
      await soundFiles.delete(c.file);
    }
  }

  /// Custom sound files, for a backup.
  Future<Map<String, Uint8List>> soundFilesForBackup() async => {
    for (final c in _customSounds) c.file: ?await soundFiles.read(c.file),
  };

  /// Vibration for phases that don't pick their own.
  /// Id of the vibration for phases that don't pick their own (never None).
  String get alertVibration => _alertVibration;

  set alertVibration(String v) {
    _alertVibration = v;
    _prefs.setString('alertVibration', v);
    notifyListeners();
  }

  /// Reads the timing, migrating the older separate Sound toggle and
  /// start/end choice.
  static AlertTiming _readTiming(SharedPreferences p) {
    final saved = p.getString('soundTiming');
    for (final t in AlertTiming.values) {
      if (t.name == saved) return t;
    }
    if (p.getBool('sound') == false) return AlertTiming.off;
    return p.getBool('soundAtStart') == true
        ? AlertTiming.start
        : AlertTiming.end;
  }

  AlertTiming get soundTiming => _soundTiming;

  set soundTiming(AlertTiming v) {
    _soundTiming = v;
    _prefs.setString('soundTiming', v.name);
    notifyListeners();
  }

  /// Vibration timing, migrating the older Vibrate switch (which buzzed
  /// at the same moment as the sound).
  static AlertTiming _readVibrateTiming(SharedPreferences p) {
    final saved = p.getString('vibrateTiming');
    for (final t in AlertTiming.values) {
      if (t.name == saved) return t;
    }
    if (p.getBool('vibrate') == false) return AlertTiming.off;
    return p.getBool('soundAtStart') == true
        ? AlertTiming.start
        : AlertTiming.end;
  }

  AlertTiming get vibrateTiming => _vibrateTiming;

  set vibrateTiming(AlertTiming v) {
    _vibrateTiming = v;
    _prefs.setString('vibrateTiming', v.name);
    notifyListeners();
  }

  /// Timer screen without countdown or ring: just the phase, its number
  /// and the buttons.
  bool get minimal => _minimal;

  set minimal(bool v) {
    _minimal = v;
    _prefs.setBool('minimal', v);
    notifyListeners();
  }

  /// Desktop: keep the window above other windows.
  bool get alwaysOnTop => _alwaysOnTop;

  set alwaysOnTop(bool v) {
    _alwaysOnTop = v;
    _prefs.setBool('alwaysOnTop', v);
    setWindowAlwaysOnTop(v);
    notifyListeners();
  }

  /// Desktop: show the running phase as the Discord status, for every
  /// timer.
  bool get discordStatus => _discordStatus;

  set discordStatus(bool v) {
    _discordStatus = v;
    _prefs.setBool('discordStatus', v);
    notifyListeners();
  }

  NotificationMode get notifications => _notifications;

  set notifications(NotificationMode v) {
    _notifications = v;
    _prefs.setString('notifications', v.name);
    notifyListeners();
  }

  /// Whether any sound plays.
  bool get sound => _soundTiming != AlertTiming.off;

  /// Sound and buzz when a phase starts (else when it ends).
  bool get soundAtStart => _soundTiming == AlertTiming.start;

  AppearanceMode get appearance => _appearance;
  AccentPalette get accent => _accent;
  AppStyle get style => _style;

  /// Id of the sound for phases that don't pick their own (never None).
  String get alertSound => _alertSound;

  set alertSound(String v) {
    _alertSound = v;
    _prefs.setString('alertSound', v);
    notifyListeners();
  }

  static T _byName<T extends Enum>(List<T> values, String? name, T fallback) =>
      values.firstWhere((v) => v.name == name, orElse: () => fallback);

  set appearance(AppearanceMode v) {
    _appearance = v;
    _prefs.setString('appearance', v.name);
    notifyListeners();
  }

  set accent(AccentPalette v) {
    _accent = v;
    _prefs.setString('accent', v.name);
    notifyListeners();
  }

  set style(AppStyle v) {
    _style = v;
    _prefs.setString('style', v.name);
    notifyListeners();
  }
}
