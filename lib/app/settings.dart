// App-wide settings (theme and sound), saved in shared preferences and
// read synchronously at start.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset.dart';
import '../platform/window.dart';
import 'theme/house_theme.dart';

/// When the phase sound plays, or the phone vibrates.
enum AlertTiming { off, start, end }

/// What the phone's notification shows while a timer runs.
/// Off: only Android's required, collapsed "running" notice.
/// Phase: a pop-up each time a new phase starts.
/// Progress: an ongoing notification with the phase, countdown and bar.
enum NotificationMode { off, phase, progress }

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
    _minimal = _prefs.getBool('minimal') ?? false;
    _alwaysOnTop = _prefs.getBool('alwaysOnTop') ?? false;
    _notifications = _byName(
      NotificationMode.values,
      _prefs.getString('notifications'),
      NotificationMode.phase,
    );
    _soundTiming = _readTiming(_prefs);
    _vibrateTiming = _readVibrateTiming(_prefs);
    // The global default is never None (that is per phase only).
    _alertVibration = switch (AlertVibration.byName(
      _prefs.getString('alertVibration'),
    )) {
      final v? when v != AlertVibration.none => v,
      _ => AlertVibration.double,
    };
    _alertSound = switch (AlertSound.byName(_prefs.getString('alertSound'))) {
      final v? when v != AlertSound.none => v,
      _ => AlertSound.chime,
    };
  }

  final SharedPreferences _prefs;

  /// Keys saved in a backup. Older keys ('sound', 'soundAtStart',
  /// 'vibrate') are only migrated from, never backed up.
  static const backupKeys = [
    'appearance',
    'accent',
    'style',
    'soundTiming',
    'vibrateTiming',
    'alertSound',
    'alertVibration',
    'minimal',
    'notifications',
    'alwaysOnTop',
  ];

  /// Settings as they are stored, for a backup.
  Map<String, Object> toBackup() => {
    for (final k in backupKeys) k: ?_prefs.get(k),
  };

  /// Replaces every setting with [values] from a backup; missing ones go
  /// back to their defaults. Unknown names fall back the same way on read.
  Future<void> restoreBackup(Map<String, Object> values) async {
    for (final k in [...backupKeys, 'sound', 'soundAtStart', 'vibrate']) {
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
    reload();
    setWindowAlwaysOnTop(_alwaysOnTop);
  }

  late AppearanceMode _appearance;
  late AccentPalette _accent;
  late AppStyle _style;
  late bool _minimal;
  late bool _alwaysOnTop;
  late NotificationMode _notifications;
  late AlertTiming _soundTiming;
  late AlertTiming _vibrateTiming;
  late AlertSound _alertSound;
  late AlertVibration _alertVibration;

  /// Vibration for phases that don't pick their own.
  AlertVibration get alertVibration => _alertVibration;

  set alertVibration(AlertVibration v) {
    _alertVibration = v;
    _prefs.setString('alertVibration', v.name);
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

  /// Sound for phases that don't pick their own.
  AlertSound get alertSound => _alertSound;

  set alertSound(AlertSound v) {
    _alertSound = v;
    _prefs.setString('alertSound', v.name);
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
