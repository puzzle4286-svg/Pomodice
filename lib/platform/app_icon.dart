// The launcher icon (Android only) follows the Style setting: Flat, Neon or
// Grayscale. Android itself keeps which launcher entry is enabled. See
// android/.../AppIcon.kt.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// [name] is shared with AppIcon.kt and matches [AppStyle]'s names.
enum AppIconChoice {
  // Flat is the default, like the Style setting (see the manifest).
  flat,
  neon,
  grayscale;

  static AppIconChoice parse(Object? value) =>
      values.where((c) => c.name == value).firstOrNull ?? flat;
}

/// Reads and switches the launcher icon. An interface so widget tests can
/// run without Android.
abstract interface class AppIconService {
  Future<AppIconChoice> current();
  Future<void> set(AppIconChoice icon);
}

class AndroidAppIconService implements AppIconService {
  const AndroidAppIconService();

  static const _channel = MethodChannel('pomodice/app_icon');

  @override
  Future<AppIconChoice> current() async =>
      AppIconChoice.parse(await _channel.invokeMethod<String>('current'));

  @override
  Future<void> set(AppIconChoice icon) =>
      _channel.invokeMethod<void>('set', icon.name);
}

/// Replaced in tests.
AppIconService appIconService = const AndroidAppIconService();

/// Keeps the launcher icon matching [style] (read whenever [changes]
/// notifies). Android applies a change once the user leaves the app.
void syncAppIconWithStyle(Listenable changes, String Function() style) {
  String? last;
  void sync() {
    final want = style();
    if (want == last) return;
    last = want;
    appIconService.set(AppIconChoice.parse(want)).catchError((Object e) {
      debugPrint('Could not change the app icon: $e');
    });
  }

  changes.addListener(sync);
  sync();
}
