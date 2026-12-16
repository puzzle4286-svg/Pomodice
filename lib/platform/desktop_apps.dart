// The apps installed on a Linux computer, read from their .desktop files,
// for choosing which apps a phase blocks.

import 'dart:io';
import 'dart:typed_data';

/// An app in the desktop's app menu.
class DesktopApp {
  const DesktopApp({
    required this.id,
    required this.name,
    this.icon,
    this.categories = const [],
    this.terminal = false,
  });

  /// The .desktop file id without ".desktop", e.g. "firefox_firefox" or
  /// "org.gnome.Nautilus": what GNOME Shell matches windows to.
  final String id;
  final String name;
  final String? icon;
  final List<String> categories;

  /// Runs in a terminal (Terminal=true), like vim.
  final bool terminal;

  /// Settings, terminals, file managers and other system tools: listed
  /// after the apps one would usually block.
  bool get system =>
      terminal ||
      name.endsWith(' Settings') ||
      categories.any(_systemCategories.contains);

  static const _systemCategories = {
    'Settings',
    'System',
    'TerminalEmulator',
    'FileManager',
    'Filesystem',
    'Monitor',
    'Core',
    'PackageManager',
    'HardwareSettings',
    'DesktopSettings',
    'Accessibility',
  };
}

String get _home => Platform.environment['HOME'] ?? '';

List<String> get _dataDirs {
  final home = Platform.environment['XDG_DATA_HOME'] ?? '$_home/.local/share';
  final dirs =
      (Platform.environment['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share')
          .split(':')
          .where((d) => d.isNotEmpty);
  return {
    home,
    ...dirs,
    '$home/.local/share/flatpak/exports/share',
    '/var/lib/flatpak/exports/share',
    '/var/lib/snapd/desktop',
  }.toList();
}

/// Apps shown in the app menu, without Pomodice itself. The first .desktop
/// file for an id wins, the user's own first, as XDG says.
List<DesktopApp> installedDesktopApps() {
  final byId = <String, DesktopApp>{};
  final hidden = <String>{};
  for (final dir in _dataDirs) {
    final apps = Directory('$dir/applications');
    if (!apps.existsSync()) continue;
    final List<FileSystemEntity> files;
    try {
      files = apps.listSync(recursive: true, followLinks: true);
    } catch (_) {
      continue;
    }
    for (final f in files) {
      if (f is! File || !f.path.endsWith('.desktop')) continue;
      final id = f.path
          .substring(apps.path.length + 1, f.path.length - '.desktop'.length)
          .replaceAll('/', '-');
      if (byId.containsKey(id) || hidden.contains(id)) continue;
      final app = _parse(f, id);
      if (app == null) {
        hidden.add(id);
      } else {
        byId[id] = app;
      }
    }
  }
  return byId.values
      .where((a) => !a.id.startsWith('com.brucewayne.pomodice'))
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

DesktopApp? _parse(File f, String id) {
  final List<String> lines;
  try {
    lines = f.readAsLinesSync();
  } catch (_) {
    return null;
  }
  final v = <String, String>{};
  var inEntry = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('[')) {
      inEntry = line == '[Desktop Entry]';
      continue;
    }
    if (!inEntry || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq < 0) continue;
    v.putIfAbsent(
      line.substring(0, eq).trim(),
      () => line.substring(eq + 1).trim(),
    );
  }
  final desktops = (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').split(
    ':',
  );
  final only = v['OnlyShowIn']?.split(';').where((s) => s.isNotEmpty);
  final not = v['NotShowIn']?.split(';').where((s) => s.isNotEmpty);
  if (v['Type'] != 'Application' ||
      v['NoDisplay'] == 'true' ||
      v['Hidden'] == 'true' ||
      v['Exec'] == null ||
      v['Name'] == null ||
      (only != null && !only.any(desktops.contains)) ||
      (not != null && not.any(desktops.contains))) {
    return null;
  }
  return DesktopApp(
    id: id,
    name: v['Name']!,
    icon: v['Icon'],
    categories: (v['Categories'] ?? '')
        .split(';')
        .where((s) => s.isNotEmpty)
        .toList(),
    terminal: v['Terminal'] == 'true',
  );
}

/// The app's icon as PNG bytes, or null (SVG-only icons fall back to a
/// generic icon).
Uint8List? desktopIconPng(String? icon) {
  if (icon == null || icon.isEmpty) return null;
  try {
    if (icon.startsWith('/')) {
      final f = File(icon);
      return icon.endsWith('.png') && f.existsSync()
          ? f.readAsBytesSync()
          : null;
    }
    final themes = _iconThemes();
    for (final dir in [..._dataDirs.map((d) => '$d/icons'), '$_home/.icons']) {
      for (final theme in themes) {
        for (final size in const [64, 96, 128, 48, 256, 32, 512]) {
          for (final sub in const ['apps', 'applications']) {
            final f = File('$dir/$theme/${size}x$size/$sub/$icon.png');
            if (f.existsSync()) return f.readAsBytesSync();
          }
        }
      }
    }
    for (final dir in _dataDirs) {
      final f = File('$dir/pixmaps/$icon.png');
      if (f.existsSync()) return f.readAsBytesSync();
    }
  } catch (_) {}
  return null;
}

List<String>? _themesCache;

List<String> _iconThemes() => _themesCache ??= () {
  final out = <String>[];
  try {
    final r = Process.runSync('gsettings', [
      'get',
      'org.gnome.desktop.interface',
      'icon-theme',
    ]);
    final t = (r.stdout as String).trim().replaceAll("'", '');
    if (r.exitCode == 0 && t.isNotEmpty) out.add(t);
  } catch (_) {}
  return [...out, 'hicolor', 'Adwaita', 'breeze', 'Papirus'];
}();
