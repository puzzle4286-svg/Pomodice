// App-wide settings (theme and sound), saved in shared preferences and
// read synchronously at start.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme/house_theme.dart';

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
      _sound = _prefs.getBool('sound') ?? true,
      _vibrate = _prefs.getBool('vibrate') ?? true;

  final SharedPreferences _prefs;
  AppearanceMode _appearance;
  AccentPalette _accent;
  AppStyle _style;
  bool _sound;
  bool _vibrate;

  AppearanceMode get appearance => _appearance;
  AccentPalette get accent => _accent;
  AppStyle get style => _style;
  bool get sound => _sound;
  bool get vibrate => _vibrate;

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

  set sound(bool v) {
    _sound = v;
    _prefs.setBool('sound', v);
    notifyListeners();
  }

  /// True the first time a one-time hint [id] is asked for, then never again.
  bool takeHint(String id) {
    final key = 'ui.hint.$id';
    if (_prefs.getBool(key) ?? false) return false;
    _prefs.setBool(key, true);
    return true;
  }

  set vibrate(bool v) {
    _vibrate = v;
    _prefs.setBool('vibrate', v);
    notifyListeners();
  }
}
