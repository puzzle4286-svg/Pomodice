// The launcher icon follows the Style setting: Flat, Neon or Grayscale.
// Android itself keeps which launcher entry is enabled (see
// android/.../AppIcon.kt). On Linux the installed menu icon is replaced
// (see [LinuxAppIconService]).

import 'dart:io';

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

/// Linux, when installed by install.sh or tool/install_linux_dev.sh: the
/// install folder's `share/` holds every icon and the app ID. The menu
/// entry's `Icon=` line is pointed at the chosen icon's full path there.
/// Desktops reload a changed menu entry, but they keep an icon they
/// already loaded under a name and don't see icon names added after they
/// started (GNOME then shows a cog), so a full path is the reliable way.
class LinuxAppIconService implements AppIconService {
  LinuxAppIconService._(this._share, this._id, this._data);

  final String _share;
  final String _id;
  final String _data;

  static LinuxAppIconService? find() {
    if (kIsWeb || !Platform.isLinux) return null;
    final share = '${File(Platform.resolvedExecutable).parent.path}/share';
    final idFile = File('$share/app_id');
    if (!idFile.existsSync()) return null;
    final env = Platform.environment;
    return LinuxAppIconService._(
      share,
      idFile.readAsStringSync().trim(),
      env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share',
    );
  }

  File get _desktop => File('$_data/applications/$_id.desktop');

  String _iconName(AppIconChoice icon) =>
      '$_share/pomodice${icon == AppIconChoice.flat ? '' : '_${icon.name}'}.png';

  @override
  Future<AppIconChoice> current() async {
    if (!_desktop.existsSync()) return AppIconChoice.flat;
    final lines = await _desktop.readAsLines();
    final name = lines
        .where((l) => l.startsWith('Icon='))
        .firstOrNull
        ?.substring(5);
    return AppIconChoice.values.firstWhere(
      (c) => _iconName(c) == name,
      orElse: () => AppIconChoice.flat,
    );
  }

  @override
  Future<void> set(AppIconChoice icon) async {
    if (!_desktop.existsSync()) return;
    final name = _iconName(icon);
    final lines = await _desktop.readAsLines();
    final updated = [
      for (final l in lines) l.startsWith('Icon=') ? 'Icon=$name' : l,
    ];
    if (listEquals(lines, updated)) return;
    // Written aside and renamed into place, so the desktop sees one change.
    final tmp = File('${_desktop.path}.new');
    await tmp.writeAsString('${updated.join('\n')}\n');
    await tmp.rename(_desktop.path);
  }
}

/// Replaced in tests.
AppIconService appIconService = const AndroidAppIconService();

/// Keeps the launcher icon matching [style] (read whenever [changes]
/// notifies). Android applies a change once the user leaves the app;
/// Linux right away.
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
