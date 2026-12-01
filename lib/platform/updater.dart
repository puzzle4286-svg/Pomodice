import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../engine/run_controller.dart';

/// Linux only: when Pomodice was installed with `install.sh`, checks
/// GitHub once per start for a newer release and offers to update. The
/// update reruns the installed `install.sh`, then restarts the app (or
/// asks first while a timer is running).
class Updater {
  Updater._(this._dir, this.current);

  static const _repo = 'puzzle4286-svg/Pomodice';

  /// The install folder (holds `pomodice`, `VERSION`, `install.sh`).
  final String _dir;

  /// The installed version, e.g. `0.2.0`.
  final String current;

  /// Null unless this is a release build installed by `install.sh`.
  static Updater? find() {
    if (kIsWeb || !Platform.isLinux || !kReleaseMode) return null;
    final dir = File(Platform.resolvedExecutable).parent.path;
    final version = File('$dir/VERSION');
    if (!version.existsSync() || !File('$dir/install.sh').existsSync()) {
      return null;
    }
    return Updater._(dir, version.readAsStringSync().trim());
  }

  /// The newest release's version when it is newer than [current] and has
  /// a Linux build for this machine; otherwise null (also when offline).
  Future<String?> newerVersion() async {
    final arch = Abi.current() == Abi.linuxX64 ? 'x64' : null;
    if (arch == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$_repo/releases/latest'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'Pomodice');
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final json = jsonDecode(await response.transform(utf8.decoder).join());
      final latest = (json['tag_name'] as String).replaceFirst('v', '');
      final hasLinux = (json['assets'] as List).any(
        (a) => a['name'] == 'pomodice-linux-$arch.tar.gz',
      );
      return hasLinux && isNewer(latest, current) ? latest : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Downloads and installs the newest release. Returns the error output
  /// when it fails.
  Future<String?> install() async {
    final result = await Process.run('bash', ['$_dir/install.sh']);
    return result.exitCode == 0 ? null : '${result.stderr}'.trim();
  }

  /// Starts the (new) app and closes this one.
  Future<void> restart() async {
    await Process.start(
      '$_dir/pomodice',
      const [],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// Checks for an update and, if there is one, shows it in [messenger].
  static Future<void> offer(
    GlobalKey<ScaffoldMessengerState> messenger,
    RunController runs,
  ) async {
    final updater = find();
    final latest = await updater?.newerVersion();
    if (updater == null || latest == null) return;

    void show(String text, {String? action, VoidCallback? onPressed}) {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            duration: action == null
                ? const Duration(seconds: 6)
                : const Duration(days: 1),
            showCloseIcon: action != null,
            action: action == null
                ? null
                : SnackBarAction(label: action, onPressed: onPressed!),
          ),
        );
    }

    show(
      'Pomodice $latest is available.',
      action: 'Update',
      onPressed: () async {
        show('Updating to Pomodice $latest…');
        final error = await updater.install();
        if (error != null) {
          show('Could not update: $error');
          return;
        }
        final running = runs.run != null && !runs.run!.finished;
        if (!running) return updater.restart();
        show(
          'Pomodice $latest is installed. Restart to use it; '
          'this stops the running timer.',
          action: 'Restart',
          onPressed: updater.restart,
        );
      },
    );
  }

  /// Whether version [a] (e.g. `0.10.1`) is newer than [b].
  @visibleForTesting
  static bool isNewer(String a, String b) {
    List<int> parts(String v) =>
        v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }
}
