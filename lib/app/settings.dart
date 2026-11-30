// App-wide settings (theme and sound), saved in shared preferences and
// read synchronously at start.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset.dart';
import 'theme/house_theme.dart';

/// When the phase sound plays (and the phone buzzes).
enum SoundTiming { off, start, end }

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
      _vibrate = _prefs.getBool('vibrate') ?? true,
      _alertSound =
          AlertSound.byName(_prefs.getString('alertSound')) ?? AlertSound.chime;

  final SharedPreferences _prefs;
  AppearanceMode _appearance;
  AccentPalette _accent;
  AppStyle _style;
  SoundTiming _soundTiming;
  bool _vibrate;
  AlertSound _alertSound;

  /// Reads the timing, migrating the older separate Sound toggle and
  /// start/end choice.
  static SoundTiming _readTiming(SharedPreferences p) {
    final saved = p.getString('soundTiming');
    for (final t in SoundTiming.values) {
      if (t.name == saved) return t;
    }
    if (p.getBool('sound') == false) return SoundTiming.off;
    return p.getBool('soundAtStart') == true
        ? SoundTiming.start
        : SoundTiming.end;
  }

  SoundTiming get soundTiming => _soundTiming;

  set soundTiming(SoundTiming v) {
    _soundTiming = v;
    _prefs.setString('soundTiming', v.name);
    notifyListeners();
  }

  /// Whether any sound plays.
  bool get sound => _soundTiming != SoundTiming.off;

  /// Sound and buzz when a phase starts (else when it ends).
  bool get soundAtStart => _soundTiming == SoundTiming.start;

  AppearanceMode get appearance => _appearance;
  AccentPalette get accent => _accent;
  AppStyle get style => _style;
  bool get vibrate => _vibrate;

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

  set vibrate(bool v) {
    _vibrate = v;
    _prefs.setBool('vibrate', v);
    notifyListeners();
  }
}
