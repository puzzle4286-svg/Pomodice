import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/settings.dart';
import 'data/preset_store.dart';
import 'platform/window.dart';
import 'ui/timer_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final settings = AppSettings(prefs);
  await setUpWindow(prefs, alwaysOnTop: settings.alwaysOnTop);
  final store = PresetStore(prefs);
  runApp(RandoroApp(settings: settings, store: store));
  // Debug builds only: RANDORO_DEBUG_START=<n> opens timer n at launch
  // (for testing window behaviour without clicking).
  final start = kDebugMode && !kIsWeb
      ? int.tryParse(Platform.environment['RANDORO_DEBUG_START'] ?? '')
      : null;
  if (start != null && start < store.presets.length) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      RandoroApp.navigator.currentState?.push(
        MaterialPageRoute(
          builder: (_) => TimerScreen(preset: store.presets[start]),
        ),
      );
    });
  }
}
