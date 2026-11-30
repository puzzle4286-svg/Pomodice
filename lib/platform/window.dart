// The desktop window: minimum size, remembered size and position, always
// on top, and coming to the front when a notification is clicked.
// Does nothing on phones.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows);

const _boundsKeys = [
  'ui.window.x',
  'ui.window.y',
  'ui.window.w',
  'ui.window.h',
];

/// macOS and Windows: whole window, title bar included (about 30 px), so
/// the app area below it is roughly a 200 × 200 square, enough for the
/// timer ring. Linux sets its square minimum natively.
const minWindowSize = Size(200, 230);

/// On Linux the runner (linux/runner/my_application.cc) does the size,
/// position and minimum itself: GTK needs them before the window exists.
bool get _linux => defaultTargetPlatform == TargetPlatform.linux;
const _linuxWindow = MethodChannel('pomodice/window');

/// Call before runApp.
Future<void> setUpWindow(
  SharedPreferences prefs, {
  required bool alwaysOnTop,
}) async {
  if (!isDesktop) return;
  try {
    await windowManager.ensureInitialized();
    if (_linux) {
      await windowManager.setAlwaysOnTop(alwaysOnTop);
      return;
    }
    final saved = _savedBounds(prefs);
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        title: 'Pomodice',
        minimumSize: minWindowSize,
        size: saved?.size ?? const Size(1280, 720),
        center: saved == null,
        alwaysOnTop: alwaysOnTop,
      ),
      () async {
        // Position is ignored where the desktop decides it (Wayland).
        if (saved != null) await windowManager.setBounds(saved);
        await windowManager.show();
        await windowManager.focus();
      },
    );
    windowManager.addListener(_BoundsSaver(prefs));
  } catch (e) {
    debugPrint('Could not set up the window: $e');
  }
}

Rect? _savedBounds(SharedPreferences prefs) {
  final v = [for (final k in _boundsKeys) prefs.getDouble(k)];
  if (v.any((e) => e == null)) return null;
  final [x, y, w, h] = v.cast<double>();
  if (w < minWindowSize.width || h < minWindowSize.height) return null;
  return Rect.fromLTWH(x, y, w, h);
}

/// Saves the window's bounds shortly after it stops moving or resizing.
class _BoundsSaver with WindowListener {
  _BoundsSaver(this.prefs);

  final SharedPreferences prefs;
  Timer? _debounce;

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        if (await windowManager.isMaximized() ||
            await windowManager.isFullScreen()) {
          return;
        }
        final b = await windowManager.getBounds();
        final values = [b.left, b.top, b.width, b.height];
        for (var i = 0; i < 4; i++) {
          await prefs.setDouble(_boundsKeys[i], values[i]);
        }
      } catch (e) {
        debugPrint('Could not save the window size: $e');
      }
    });
  }

  // Linux reports "resize"/"move" while it happens; macOS and Windows
  // report "resized"/"moved" at the end. Either way, save once it settles.
  @override
  void onWindowResize() => _schedule();

  @override
  void onWindowMove() => _schedule();

  @override
  void onWindowResized() => _schedule();

  @override
  void onWindowMoved() => _schedule();
}

/// Brings the window forward (e.g. a notification was clicked). Some
/// desktops only flag it as wanting attention instead.
///
/// [activationToken] (Linux) comes from the notification that was clicked
/// and lets the desktop give the window focus.
Future<void> bringToFront({String? activationToken}) async {
  if (!isDesktop) return;
  try {
    if (_linux) {
      await _linuxWindow.invokeMethod<void>('present', {
        'token': activationToken,
      });
      return;
    }
    await windowManager.show();
    await windowManager.focus();
  } catch (e) {
    debugPrint('Could not bring the window forward: $e');
  }
}

Future<void> setWindowAlwaysOnTop(bool v) async {
  if (!isDesktop) return;
  try {
    await windowManager.setAlwaysOnTop(v);
  } catch (e) {
    debugPrint('Could not change always on top: $e');
  }
}
