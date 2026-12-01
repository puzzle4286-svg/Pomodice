// The Android home-screen widget for one chosen timer (see
// android/.../StartWidget.kt). Dart keeps the widget's list of timers and
// the running timer's state up to date, and carries out its buttons (start,
// stop, pause, skip) without opening the app.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/settings.dart';
import '../app/theme/house_theme.dart';
import '../data/preset_store.dart';
import '../engine/run_controller.dart';
import '../engine/timer_run.dart';
import '../models/preset.dart';

const _channel = MethodChannel('pomodice/widget');

void setUpHomeWidget(PresetStore store, RunController runs) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  void sendPresets() => _send('setPresets', presetsJson(store.presets));
  // The widget follows Appearance and Style (Flat, Neon, Grayscale).
  final settings = runs.settings;
  String? lastTheme;
  void sendTheme() {
    final json = themeJson(settings);
    if (json == lastTheme) return;
    lastTheme = json;
    _send('setTheme', json);
  }

  String? lastRun;
  runs.onState = (run) {
    final json = run == null ? null : runJson(run);
    if (json == lastRun) return;
    lastRun = json;
    _send('setRun', json);
  };

  _channel.setMethodCallHandler((call) async {
    if (call.method == 'command') {
      widgetCommand(store, runs, Map<String, Object?>.from(call.arguments));
    }
  });
  store.addListener(sendPresets);
  settings.addListener(sendTheme);
  sendTheme();
  sendPresets();
  _send('setRun', null); // nothing runs yet after a (re)start
  // Buttons pressed before Dart was listening (they started the engine).
  _channel.invokeListMethod<Object?>('takeCommands').then((list) {
    for (final c in list ?? const []) {
      widgetCommand(store, runs, Map<String, Object?>.from(c as Map));
    }
  }, onError: (Object e) => debugPrint('Could not read widget taps: $e'));
}

void _send(String method, String? json) =>
    _channel.invokeMethod<void>(method, json).catchError((Object e) {
      debugPrint('Could not update the widget: $e');
    });

/// Carries out a widget button: start (with a presetId), stop, pause
/// (toggles) or skip.
@visibleForTesting
void widgetCommand(
  PresetStore store,
  RunController runs,
  Map<String, Object?> command,
) {
  switch (command['action']) {
    case 'start':
      final id = command['presetId'];
      final preset = store.presets.where((p) => p.id == id).firstOrNull;
      if (preset == null) return;
      final r = runs.run;
      // Already running: leave it.
      if (r != null && !r.finished && r.preset.id == id) return;
      runs.start(preset);
    case 'stop':
      runs.stop();
    case 'pause':
      runs.togglePause();
    case 'skip':
      runs.skip();
  }
}

/// What the widget shows of each timer.
@visibleForTesting
String presetsJson(List<Preset> presets) => jsonEncode([
  for (final p in presets)
    {
      'id': p.id,
      'name': p.name,
      'color': p.color,
      'phase': switch (p.phases.firstOrNull) {
        null => '',
        final f => phaseName(f),
      },
    },
]);

/// What the widget shows of the running timer. The countdown runs on the
/// launcher, so this only changes at phase changes and pauses.
@visibleForTesting
String runJson(TimerRun run) {
  final c = run.current!;
  return jsonEncode({
    'presetId': run.preset.id,
    'phase': phaseTitle(run),
    'count': 'Phase ${c.index + 1} of ${run.preset.phases.length}',
    'round': run.preset.loop ? 'Round ${run.round}' : '',
    'detail': c.detail,
    'next': [
      for (final i in upcomingPhases(run)) phaseName(run.preset.phases[i]),
    ],
    'paused': run.paused,
    'endsAt': run.endsAt?.millisecondsSinceEpoch ?? 0,
    'remaining': run.paused ? run.remaining.inMilliseconds : 0,
    'total': c.seconds * 1000,
  });
}

/// The widget's colours: the app's theme for the current Appearance and
/// Style. Timers keep their own colour (grey with Grayscale).
@visibleForTesting
String themeJson(AppSettings settings) {
  final scheme = buildTheme(
    settings.appearance,
    settings.accent,
    style: settings.style,
  ).colorScheme;
  return jsonEncode({
    'style': settings.style.name,
    'background': scheme.surfaceContainer.toARGB32(),
    // The app's timer ring track.
    'track': scheme.surfaceContainerHighest.toARGB32(),
    'text': scheme.onSurface.toARGB32(),
    // Grayscale has no timer colours; the widget uses this grey instead.
    'primary': scheme.primary.toARGB32(),
    'muted': scheme.onSurfaceVariant.toARGB32(),
  });
}
