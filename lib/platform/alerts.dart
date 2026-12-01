// Sound, vibration and the background "running timer" service.
//
// On Android these go through MainActivity's "pomodice/alerts" channel:
// sounds play from a SoundPool on the alarm stream, vibration uses the
// real vibrator, and a foreground service keeps the timer running in the
// background or with the screen off. Elsewhere sounds use audioplayers,
// vibration falls back to haptic feedback, there is no service, and
// notifications go through the desktop's own notification system.

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/sound_files.dart';
import '../models/sound.dart';
import 'window.dart';

const _channel = MethodChannel('pomodice/alerts');

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

AudioPlayer? _player;

Future<void> playSound(SoundOption sound) async {
  if (sound.isNone) return;
  try {
    // Custom sounds play from their copy in the app's folder.
    final custom = sound.custom;
    final path = custom == null ? null : await soundFiles.path(custom.file);
    if (custom != null && path == null) throw 'file missing';
    if (_android) {
      await _channel.invokeMethod<void>('playSound', {
        'name': sound.id,
        'path': ?path,
      });
      return;
    }
    final p = _player ??= AudioPlayer();
    await p.stop();
    await p.play(
      path != null ? DeviceFileSource(path) : AssetSource(sound.builtIn!.asset),
    );
  } catch (e) {
    debugPrint('Could not play ${sound.id}: $e');
    SystemSound.play(SystemSoundType.alert);
  }
}

Future<void> vibrate(VibrationOption v) => vibratePattern(v.pattern);

/// Plays off/on milliseconds; replaces any vibration still running.
Future<void> vibratePattern(List<int> pattern) async {
  if (pattern.length < 2) return;
  try {
    if (_android) {
      await _channel.invokeMethod<void>('vibrate', {'pattern': pattern});
    } else {
      await HapticFeedback.heavyImpact();
    }
  } catch (e) {
    debugPrint('Could not vibrate: $e');
  }
}

/// Stops any vibration (Android only).
Future<void> stopVibration() async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<void>('stopVibration');
  } catch (e) {
    debugPrint('Could not stop vibrating: $e');
  }
}

/// Starts or updates the background service and its notification.
/// [endsAt] shows a live countdown; null (paused) shows none.
///
/// [mode] is the Notifications setting (by name). [progress] is 0–1 for
/// the bar (progress mode). With [newPhase], phase mode pops up
/// [phaseTitle] / [phaseText].
Future<void> showRunning({
  required String mode,
  bool appVisible = true,
  String endsText = '',
  required String title,
  required String text,
  DateTime? endsAt,
  double? progress,
  bool newPhase = false,
  String phaseTitle = '',
  String phaseText = '',
}) async {
  if (!_android) {
    return _desktopNotify(
      mode: mode,
      appVisible: appVisible,
      newPhase: newPhase,
      title: phaseTitle,
      body: endsText.isEmpty ? phaseText : '$phaseText · $endsText',
    );
  }
  try {
    await _channel.invokeMethod<void>('startRun', {
      'mode': mode,
      'title': title,
      'text': text,
      'endsAt': endsAt?.millisecondsSinceEpoch ?? 0,
      'progress': progress == null ? -1 : (progress * 1000).round(),
      'newPhase': newPhase,
      'phaseTitle': phaseTitle,
      'phaseText': phaseText,
    });
  } catch (e) {
    debugPrint('Could not start the background service: $e');
  }
}

Future<void> stopRunning() async {
  if (!_android) {
    await _clearDesktop();
    return;
  }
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

/// Asks to let Pomodice run without battery limits.
Future<void> requestBatteryUnrestricted() async {
  if (!_android) return;
  try {
    await _channel.invokeMethod<void>('requestBattery');
  } catch (e) {
    debugPrint('Could not open battery settings: $e');
  }
}

// Desktop notifications. There is no ongoing notification area there, so
// both modes post one notification that the next replaces: "New phase"
// when a phase starts, "Progress" also when the run is paused or resumed.
// Only while the window isn't in front (and not pinned on top).
//
// Linux talks to the notification server over D-Bus directly, so clicks
// and their activation tokens always arrive (the plugin sometimes lost
// clicks when the closing signal raced the click). macOS and Windows use
// flutter_local_notifications.

void _log(String m) =>
    debugPrint('[notify ${DateTime.now().toIso8601String()}] $m');

Future<void> _desktopNotify({
  required String mode,
  required bool appVisible,
  required bool newPhase,
  required String title,
  required String body,
}) async {
  if (kIsWeb || mode == 'off') return;
  // Desktop has no live countdown, so Progress (phone only) works
  // like New phase: one notification per new phase.
  if (!newPhase || appVisible) return;
  _log('show "$title" · $body');
  if (defaultTargetPlatform == TargetPlatform.linux) {
    await _LinuxNotifier.instance.show(title, body);
  } else {
    await _PluginNotifier.show(title, body);
  }
}

Future<void> _clearDesktop() async {
  if (kIsWeb) return;
  if (defaultTargetPlatform == TargetPlatform.linux) {
    await _LinuxNotifier.maybeInstance?.close();
  } else {
    await _PluginNotifier.clear();
  }
}

/// org.freedesktop.Notifications, spoken to directly.
class _LinuxNotifier {
  _LinuxNotifier._() {
    const iface = 'org.freedesktop.Notifications';
    DBusRemoteObjectSignalStream(
      object: _server,
      interface: iface,
      name: 'ActivationToken',
      signature: DBusSignature('us'),
    ).listen((s) {
      final id = (s.values[0] as DBusUint32).value;
      if (_ours.contains(id)) _tokens[id] = (s.values[1] as DBusString).value;
    });
    DBusRemoteObjectSignalStream(
      object: _server,
      interface: iface,
      name: 'ActionInvoked',
      signature: DBusSignature('us'),
    ).listen((s) {
      final id = (s.values[0] as DBusUint32).value;
      if (!_ours.contains(id)) return; // another app's notification
      final token = _tokens.remove(id);
      _log('clicked $id; token: ${token != null}');
      bringToFront(activationToken: token);
    });
    DBusRemoteObjectSignalStream(
      object: _server,
      interface: iface,
      name: 'NotificationClosed',
      signature: DBusSignature('uu'),
    ).listen((s) {
      // Keep the id a moment: the click's signal can come after this one.
      final id = (s.values[0] as DBusUint32).value;
      Timer(const Duration(seconds: 5), () {
        _ours.remove(id);
        _tokens.remove(id);
      });
    });
  }

  static _LinuxNotifier? maybeInstance;
  static _LinuxNotifier get instance => maybeInstance ??= _LinuxNotifier._();

  final _client = DBusClient.session();
  late final _server = DBusRemoteObject(
    _client,
    name: 'org.freedesktop.Notifications',
    path: DBusObjectPath('/org/freedesktop/Notifications'),
  );

  /// Ids of Pomodice's notifications that can still be clicked.
  final _ours = <int>{};
  final _tokens = <int, String>{};
  int? _current;

  Future<void> show(String title, String body) async {
    try {
      await close();
      final r = await _server.callMethod(
        'org.freedesktop.Notifications',
        'Notify',
        [
          const DBusString('Pomodice'),
          const DBusUint32(0), // always a new one, so it pops up
          const DBusString(''), // icon comes from desktop-entry
          DBusString(title),
          DBusString(body),
          DBusArray.string(['default', 'Open']),
          DBusDict.stringVariant({
            'desktop-entry': const DBusString('com.brucewayne.pomodice'),
            'suppress-sound': const DBusBoolean(true), // Pomodice plays its own
          }),
          const DBusInt32(-1),
        ],
        replySignature: DBusSignature('u'),
      );
      _current = (r.returnValues[0] as DBusUint32).value;
      _ours.add(_current!);
    } catch (e) {
      _log('could not show: $e');
    }
  }

  Future<void> close() async {
    final id = _current;
    if (id == null) return;
    _current = null;
    try {
      await _server.callMethod(
        'org.freedesktop.Notifications',
        'CloseNotification',
        [DBusUint32(id)],
        replySignature: DBusSignature(''),
      );
    } catch (_) {
      // Already gone.
    }
  }
}

/// macOS and Windows.
class _PluginNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _id = 0;

  static Future<bool> _init() async {
    if (_ready) return true;
    try {
      _ready =
          await _plugin.initialize(
            onDidReceiveNotificationResponse: (_) => bringToFront(),
            settings: const InitializationSettings(
              macOS: DarwinInitializationSettings(),
              windows: WindowsInitializationSettings(
                appName: 'Pomodice',
                appUserModelId: 'io.github.puzzle4286svg.pomodice',
                guid: '5109a6a6-e99f-49f7-bc39-b5ea66e83d10',
              ),
            ),
          ) ??
          false;
    } catch (e) {
      _log('unavailable: $e');
    }
    return _ready;
  }

  static Future<void> show(String title, String body) async {
    if (!await _init()) return;
    try {
      if (_id > 0) await _plugin.cancel(id: _id);
      await _plugin.show(
        id: ++_id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          macOS: DarwinNotificationDetails(presentSound: false),
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (e) {
      _log('could not show: $e');
    }
  }

  static Future<void> clear() async {
    if (!_ready || _id == 0) return;
    try {
      await _plugin.cancel(id: _id);
    } catch (_) {}
  }
}
