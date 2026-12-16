import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/settings.dart';
import 'data/preset_store.dart';
import 'engine/run_controller.dart';
import 'platform/app_blocker.dart';
import 'platform/app_icon.dart';
import 'platform/home_widget.dart';
import 'platform/updater.dart';
import 'platform/window.dart';
import 'ui/timer_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final settings = AppSettings(prefs);
  await setUpWindow(prefs, alwaysOnTop: settings.alwaysOnTop);
  final store = PresetStore(prefs);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    syncAppIconWithStyle(settings, () => settings.style.name);
  } else if (LinuxAppIconService.find() case final linux?) {
    appIconService = linux;
    syncAppIconWithStyle(settings, () => settings.style.name);
  }
  if (blocker is LinuxBlocker) LinuxBlocker.updateInstalled();
  final runs = RunController(settings);
  runApp(PomodiceApp(settings: settings, store: store, runs: runs));
  setUpHomeWidget(store, runs);
  Updater.offer(PomodiceApp.messenger, runs);
  // Debug builds only: POMODICE_DEBUG_START=<n> opens timer n at launch
  // (for testing window behaviour without clicking).
  final start = kDebugMode && !kIsWeb
      ? int.tryParse(Platform.environment['POMODICE_DEBUG_START'] ?? '')
      : null;
  if (start != null && start < store.presets.length) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PomodiceApp.navigator.currentState?.push(
        MaterialPageRoute(
          builder: (_) => TimerScreen(preset: store.presets[start]),
        ),
      );
    });
  }
}
