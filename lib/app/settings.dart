// App-wide settings (theme and sound), saved in shared preferences and
// read synchronously at start.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset.dart';
import 'theme/house_theme.dart';

/// When the phase sound plays, or the phone vibrates.
enum AlertTiming { off, start, end }

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs)
    : _appearance = _byName(
        AppearanceMode.values,
        _prefs.getString('appearance'),
        AppearanceMode.dark,
      ),
      _accent = _byName(
        AccentPalette.values,
        _prefs.getString('accent'),
        AccentPalette.teal,
      ),
      _style = _byName(
        AppStyle.values,
        _prefs.getString('style'),
        AppStyle.flat,
      ),
      _soundTiming = _readTiming(_prefs),
      _vibrateTiming = _readVibrateTiming(_prefs),
      _alertVibration =
          AlertVibration.byName(_prefs.getString('alertVibration')) ??
          AlertVibration.double,
      _alertSound =
          AlertSound.byName(_prefs.getString('alertSound')) ?? AlertSound.chime;

  final SharedPreferences _prefs;
  AppearanceMode _appearance;
  AccentPalette _accent;
  AppStyle _style;
  AlertTiming _soundTiming;
  AlertTiming _vibrateTiming;
  AlertSound _alertSound;
  AlertVibration _alertVibration;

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
