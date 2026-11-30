// Sound, vibration and the background "running timer" service.
//
// On Android these go through MainActivity's "randoro/alerts" channel:
// sounds play from a SoundPool on the alarm stream, vibration uses the
// real vibrator, and a foreground service keeps the timer running in the
// background or with the screen off. Elsewhere sounds use audioplayers,
// vibration falls back to haptic feedback, and there is no service.

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/preset.dart';

const _channel = MethodChannel('randoro/alerts');

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

AudioPlayer? _player;

Future<void> playSound(AlertSound sound) async {
  try {
    if (_android) {
      await _channel.invokeMethod<void>('playSound', {'name': sound.name});
      return;
    }
    final p = _player ??= AudioPlayer();
    await p.stop();
    await p.play(AssetSource(sound.asset));
  } catch (e) {
    debugPrint('Could not play ${sound.name}: $e');
    SystemSound.play(SystemSoundType.alert);
  }
}

Future<void> vibrate(AlertVibration v) async {
  try {
    if (_android) {
      await _channel.invokeMethod<void>('vibrate', {'pattern': v.pattern});
    } else {
      await HapticFeedback.heavyImpact();
    }
  } catch (e) {
    debugPrint('Could not vibrate: $e');
  }
}

/// Starts or updates the background service and its notification.
/// [endsAt] shows a live countdown; null (paused) shows none.
Future<void> showRunning({
  required String title,
  required String text,
  DateTime? endsAt,
}) async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<void>('startRun', {
      'title': title,
      'text': text,
      'endsAt': endsAt?.millisecondsSinceEpoch ?? 0,
    });
  } catch (e) {
    debugPrint('Could not start the background service: $e');
  }
}

Future<void> stopRunning() async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<void>('stopRun');
  } catch (e) {
    debugPrint('Could not stop the background service: $e');
  }
}

/// Permission states on Android (null elsewhere): notifications, battery
/// (running without battery limits), vibrate, background, wakeLock.
Future<Map<String, bool>?> permissionStatus() async {
  if (!_android) return null;
  try {
    final m = await _channel.invokeMapMethod<String, bool>('permissions');
    return m;
  } catch (e) {
    debugPrint('Could not read permissions: $e');
    return null;
  }
}

/// Shows the notification permission dialog (or the settings page once
/// Android won't show it again).
Future<void> requestNotifications() async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<bool>('requestNotifications');
  } catch (e) {
    debugPrint('Could not ask for notifications: $e');
  }
}

/// Asks to let Randoro run without battery limits.
Future<void> requestBatteryUnrestricted() async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<void>('requestBattery');
  } catch (e) {
    debugPrint('Could not open battery settings: $e');
  }
}
