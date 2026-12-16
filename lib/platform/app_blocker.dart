// App blocking: while a phase that blocks apps runs, opening one of them
// closes it (Android: back to the home screen, and its process ended) or
// minimizes its windows (Linux, through Pomodice's GNOME Shell extension).
//
// Android: AppBlocker.kt and its accessibility service, over the
// "pomodice/blocker" channel. Linux: assets/gnome-extension, installed
// into the user's GNOME Shell extensions and called over D-Bus.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_apps.dart';

/// The kind of device blocked apps are stored for: "android", "linux", or
/// null where Pomodice can't block apps (macOS, Windows, iOS).
String? get blockerPlatform {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.linux => 'linux',
    _ => null,
  };
}

/// "phone" for Android's apps, "computer" for the others.
String blockerPlatformName(String platform) =>
    platform == 'android' ? 'phone' : 'computer';

/// An app that can be blocked on this device.
class BlockableApp {
  const BlockableApp({
    required this.id,
    required this.name,
    this.icon,
    this.system = false,
  });

  final String id;
  final String name;

  /// PNG, or null for a generic icon.
  final Uint8List? icon;

  /// Settings and other system tools: listed after the rest.
  final bool system;
}

enum BlockerState {
  /// Blocking works.
  ready,

  /// Needs something from the user first; [BlockerBackend.setUp] helps.
  needsSetup,

  /// Installed, but GNOME loads it only at the next login.
  needsLogin,

  /// Can't block here.
  unsupported,
}

class BlockerStatus {
  const BlockerStatus(this.state, this.message, {this.action});

  final BlockerState state;

  /// What it means for the user, e.g. "Turn on … in Accessibility".
  final String message;

  /// The button that runs [BlockerBackend.setUp], when it helps.
  final String? action;

  bool get ready => state == BlockerState.ready;
}

/// What blocks apps on this device. Replaced in tests.
abstract interface class BlockerBackend {
  Future<BlockerStatus> status();

  /// Android: opens Accessibility settings. Linux: installs and turns on
  /// the extension.
  Future<void> setUp();

  Future<List<BlockableApp>> apps();

  /// Blocks these apps (ids of this device), replacing the previous list;
  /// empty stops blocking.
  Future<void> setBlocked(Set<String> ids);
}

BlockerBackend blocker = switch (blockerPlatform) {
  'android' => _AndroidBlocker(),
  'linux' => LinuxBlocker(),
  _ => const _NoBlocker(),
};

class _NoBlocker implements BlockerBackend {
  const _NoBlocker();

  @override
  Future<BlockerStatus> status() async => const BlockerStatus(
    BlockerState.unsupported,
    'App blocking isn\'t available on this device yet.',
  );

  @override
  Future<void> setUp() async {}

  @override
  Future<List<BlockableApp>> apps() async => const [];

  @override
  Future<void> setBlocked(Set<String> ids) async {}
}

class _AndroidBlocker implements BlockerBackend {
  static const _channel = MethodChannel('pomodice/blocker');

  @override
  Future<BlockerStatus> status() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      if (m?['enabled'] == true) {
        return const BlockerStatus(
          BlockerState.ready,
          'Blocked apps are closed while their phase runs.',
        );
      }
    } catch (e) {
      debugPrint('App blocker status failed: $e');
    }
    return const BlockerStatus(
      BlockerState.needsSetup,
      'Turn on "Pomodice app blocking" in the phone\'s Accessibility '
      'settings (under Downloaded or Installed apps). If Android says it '
      'is restricted, open Pomodice\'s App info, tap ⋮ and allow '
      'restricted settings first.',
      action: 'Open Accessibility',
    );
  }

  @override
  Future<void> setUp() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
    } catch (e) {
      debugPrint('Could not open Accessibility settings: $e');
    }
  }

  @override
  Future<List<BlockableApp>> apps() async {
    final list = await _channel.invokeListMethod<Object?>('apps') ?? const [];
    return [
      for (final e in list)
        if (e is Map && e['id'] is String)
          BlockableApp(
            id: e['id'] as String,
            name: e['name'] as String? ?? e['id'] as String,
            icon: e['icon'] as Uint8List?,
            system: e['system'] == true,
          ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<void> setBlocked(Set<String> ids) async {
    try {
      await _channel.invokeMethod<void>('setBlocked', ids.toList());
    } catch (e) {
      debugPrint('Could not set blocked apps: $e');
    }
  }
}

/// Linux: Pomodice's GNOME Shell extension minimizes the windows. Only
/// GNOME Shell can touch other apps' windows on Wayland.
class LinuxBlocker implements BlockerBackend {
  static const uuid = 'pomodice-blocker@puzzle4286svg.github.io';
  static const _path = '/io/github/puzzle4286svg/PomodiceBlocker';
  static const _iface = 'io.github.puzzle4286svg.PomodiceBlocker';
  static const _files = ['metadata.json', 'extension.js'];

  /// One connection for as long as Pomodice runs: the extension forgets
  /// a list when the connection that sent it goes away.
  DBusClient? _client;
  DBusRemoteObject get _shell => DBusRemoteObject(
    _client ??= DBusClient.session(),
    name: 'org.gnome.Shell',
    path: DBusObjectPath(_path),
  );

  Set<String> _blocked = const {};

  /// Sends the list again every few seconds while it isn't empty, in case
  /// the extension was turned off and on (it starts with an empty list).
  Timer? _resend;

  static bool get _gnome => (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
      .toUpperCase()
      .contains('GNOME');

  static String get _dir {
    final env = Platform.environment;
    final data = env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share';
    return '$data/gnome-shell/extensions/$uuid';
  }

  static bool get _installed => File('$_dir/extension.js').existsSync();

  /// The loaded extension's version, or null when it isn't running.
  Future<int?> _runningVersion() async {
    try {
      final r = await _shell.callMethod(
        _iface,
        'Version',
        const [],
        replySignature: DBusSignature('u'),
      );
      return r.returnValues.first.asUint32();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<BlockerStatus> status() async {
    if (!_gnome) {
      return const BlockerStatus(
        BlockerState.unsupported,
        'App blocking on Linux works on GNOME only.',
      );
    }
    if (await _runningVersion() != null) {
      return const BlockerStatus(
        BlockerState.ready,
        'Blocked apps are minimized while their phase runs.',
      );
    }
    if (!_installed) {
      return const BlockerStatus(
        BlockerState.needsSetup,
        'Needs Pomodice\'s small GNOME extension, which minimizes the '
        'blocked apps\' windows.',
        action: 'Install extension',
      );
    }
    if (await _userExtensionsOff()) {
      return const BlockerStatus(
        BlockerState.needsSetup,
        'Extensions are turned off in GNOME. Turn them on in the '
        'Extensions app.',
      );
    }
    return const BlockerStatus(
      BlockerState.needsLogin,
      'The GNOME extension is installed. Log out and back in once to '
      'turn it on.',
    );
  }

  static Future<bool> _userExtensionsOff() async {
    try {
      final r = await Process.run('gsettings', [
        'get',
        'org.gnome.shell',
        'disable-user-extensions',
      ]);
      return (r.stdout as String).trim() == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Writes the extension's files from the app's assets.
  static Future<void> _writeFiles() async {
    final dir = Directory(_dir);
    await dir.create(recursive: true);
    for (final name in _files) {
      final text = await rootBundle.loadString('assets/gnome-extension/$name');
      await File('${dir.path}/$name').writeAsString(text);
    }
  }

  /// Installs the extension and turns it on. GNOME only loads a newly
  /// installed extension at the next login (on Wayland), so it is also
  /// added to the enabled list directly.
  @override
  Future<void> setUp() async {
    if (!_gnome) return;
    await _writeFiles();
    try {
      final r = await Process.run('gnome-extensions', ['enable', uuid]);
      if (r.exitCode == 0) return;
    } catch (_) {}
    try {
      final cur = await Process.run('gsettings', [
        'get',
        'org.gnome.shell',
        'enabled-extensions',
      ]);
      final text = (cur.stdout as String).trim();
      if (cur.exitCode != 0 || text.contains("'$uuid'")) return;
      final list = text.replaceFirst(RegExp(r'^@as '), '');
      final next = list == '[]'
          ? "['$uuid']"
          : list.replaceFirst(RegExp(r'\]$'), ", '$uuid']");
      await Process.run('gsettings', [
        'set',
        'org.gnome.shell',
        'enabled-extensions',
        next,
      ]);
    } catch (e) {
      debugPrint('Could not turn on the GNOME extension: $e');
    }
  }

  /// At start: replaces an installed extension older than this app's, so
  /// the new one loads at the next login. Never installs one by itself.
  static Future<void> updateInstalled() async {
    if (!_gnome || !_installed) return;
    try {
      final bundled = await rootBundle.loadString(
        'assets/gnome-extension/metadata.json',
      );
      final installed = await File('$_dir/metadata.json').readAsString();
      if (installed != bundled) await _writeFiles();
    } catch (e) {
      debugPrint('Could not update the GNOME extension: $e');
    }
  }

  /// Read on another thread: hundreds of files and icon lookups.
  @override
  Future<List<BlockableApp>> apps() => Isolate.run(
    () => [
      for (final a in installedDesktopApps())
        BlockableApp(
          id: a.id,
          name: a.name,
          icon: desktopIconPng(a.icon),
          system: a.system,
        ),
    ],
  );

  @override
  Future<void> setBlocked(Set<String> ids) async {
    _blocked = {...ids};
    _resend?.cancel();
    _resend = null;
    if (_blocked.isEmpty && _client == null) return;
    await _send();
    if (_blocked.isNotEmpty) {
      _resend = Timer.periodic(const Duration(seconds: 5), (_) => _send());
    }
  }

  Future<void> _send() async {
    try {
      await _shell.callMethod(_iface, 'SetBlocked', [
        DBusArray.string(_blocked),
      ], replySignature: DBusSignature(''));
    } catch (e) {
      // Not running (yet): the status says what to do.
    }
  }
}
