// Shows the running phase on Discord as Rich Presence ("Focus phase until
// 19:52 UTC", with a countdown), straight over the desktop Discord app's
// local IPC socket: no helper script, macro or package.
//
// One connection stays open while there is something to show, because
// Discord can take half a minute to accept a new one; later changes then
// show within a second. Linux and macOS only: Discord on Windows listens on
// a named pipe, and its phone apps take no Rich Presence at all.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// The Pomodice application on discord.com/developers. Its name, "Pomodice",
/// is what Discord shows the activity as.
const discordClientId = '1579938039763828889';

/// Whether this device can show a Discord status.
bool get discordSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// What Discord shows: the phase, and when it ends (null while paused).
@immutable
class DiscordActivity {
  const DiscordActivity({required this.phase, this.endsAt});

  /// "Focus", or "Random phase" for an unnamed one.
  final String phase;
  final DateTime? endsAt;

  bool get paused => endsAt == null;

  /// "Focus phase until 19:52 UTC" or "Focus phase · paused". UTC, so it
  /// reads the same for friends in every time zone; Discord's countdown
  /// under it is local for each of them anyway.
  String get details {
    final name = phase.toLowerCase().endsWith(' phase')
        ? phase
        : '$phase phase';
    final e = endsAt?.toUtc();
    if (e == null) return '$name · paused';
    return '$name until ${e.hour.toString().padLeft(2, '0')}:'
        '${e.minute.toString().padLeft(2, '0')} UTC';
  }

  Map<String, Object> toJson() => {
    'type': 0,
    // The status line in member lists shows details, not "Pomodice".
    'status_display_type': 2,
    'details': details,
    if (endsAt case final e?) 'timestamps': {'end': e.millisecondsSinceEpoch},
  };

  @override
  bool operator ==(Object other) =>
      other is DiscordActivity &&
      other.phase == phase &&
      other.endsAt == endsAt;

  @override
  int get hashCode => Object.hash(phase, endsAt);
}

/// Where the desktop Discord app may be listening: plain installs, Snap
/// and Flatpak, each on discord-ipc-0 to 9.
List<String> discordSocketPaths(Map<String, String> env) {
  final dirs = <String>{
    for (final k in ['XDG_RUNTIME_DIR', 'TMPDIR', 'TMP', 'TEMP']) ?env[k],
    '/tmp',
  };
  const subdirs = ['', 'snap.discord/', 'app/com.discordapp.Discord/'];
  return [
    for (final d in dirs)
      for (final s in subdirs)
        for (var i = 0; i < 10; i++)
          '${d.endsWith('/') ? d : '$d/'}${s}discord-ipc-$i',
  ];
}

/// Keeps Discord showing [set]'s latest activity. Changes made while
/// connecting are not lost: the newest one is sent once Discord is ready.
class DiscordPresence {
  DiscordPresence({
    this.clientId = discordClientId,
    List<String>? socketPaths,
    this.retryAfter = const Duration(seconds: 15),
  }) : _paths = socketPaths;

  final String clientId;
  final List<String>? _paths;

  /// How long to wait after Discord wasn't there or the connection broke.
  final Duration retryAfter;

  DiscordActivity? _want;
  DiscordActivity? _shown;
  bool _hasShown = false;
  bool _working = false;
  Timer? _retry;

  Socket? _socket;
  Completer<void>? _ready;
  final _buffer = BytesBuilder();
  int _nonce = 0;
  final Map<String, Completer<void>> _replies = {};

  /// Shows [a] on Discord, or clears the status when null. Connects when
  /// there is something to show; stays connected after.
  void set(DiscordActivity? a) {
    _want = a;
    _work();
  }

  /// Clears the status and closes the connection (the setting turned off).
  Future<void> close() async {
    _want = null;
    _retry?.cancel();
    // Even mid-send: what is on Discord may not be known yet.
    if (_socket != null) {
      try {
        await _send(null).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    _drop();
  }

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    try {
      while (!_hasShown || _want != _shown) {
        final want = _want;
        if (_socket == null) {
          // Nothing to clear on a new connection.
          if (want == null) {
            _shown = null;
            _hasShown = true;
            break;
          }
          if (!await _connect()) {
            _retry?.cancel();
            _retry = Timer(retryAfter, _work);
            break;
          }
        }
        await _send(want);
        _shown = want;
        _hasShown = true;
      }
    } catch (err) {
      debugPrint('Discord status: $err');
      _drop();
      if (_want != null) {
        _retry?.cancel();
        _retry = Timer(retryAfter, _work);
      }
    } finally {
      _working = false;
    }
  }

  Future<bool> _connect() async {
    for (final path in _paths ?? discordSocketPaths(Platform.environment)) {
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        continue;
      }
      try {
        final s = await Socket.connect(
          InternetAddress(path, type: InternetAddressType.unix),
          0,
        );
        _socket = s;
        _ready = Completer<void>();
        s.listen(_onData, onDone: _drop, onError: (_) => _drop());
        _write(0, {'v': 1, 'client_id': clientId});
        // Discord sometimes takes half a minute to say it is ready.
        await _ready!.future.timeout(const Duration(seconds: 60));
        return true;
      } catch (err) {
        debugPrint('Discord status: $path: $err');
        _drop();
      }
    }
    return false;
  }

  Future<void> _send(DiscordActivity? a) {
    final nonce = '${++_nonce}';
    final reply = _replies[nonce] = Completer<void>();
    _write(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {'pid': pid, 'activity': a?.toJson()},
      'nonce': nonce,
    });
    return reply.future.timeout(const Duration(seconds: 10));
  }

  void _write(int op, Object payload) {
    final body = utf8.encode(jsonEncode(payload));
    final head = ByteData(8)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, body.length, Endian.little);
    _socket!.add([...head.buffer.asUint8List(), ...body]);
  }

  void _onData(Uint8List data) {
    _buffer.add(data);
    var bytes = _buffer.takeBytes();
    while (bytes.length >= 8) {
      final head = ByteData.sublistView(bytes, 0, 8);
      final op = head.getUint32(0, Endian.little);
      final length = head.getUint32(4, Endian.little);
      if (bytes.length < 8 + length) break;
      final body = utf8.decode(bytes.sublist(8, 8 + length));
      bytes = bytes.sublist(8 + length);
      _onFrame(op, body);
    }
    _buffer.add(bytes);
  }

  void _onFrame(int op, String body) {
    switch (op) {
      case 2: // close
        _drop();
      case 3: // ping
        _write(4, jsonDecode(body) as Object);
      case 1:
        final j = jsonDecode(body);
        if (j is! Map) return;
        if (j['evt'] == 'READY') {
          if (_ready?.isCompleted == false) _ready!.complete();
        } else if (_replies.remove(j['nonce']) case final c?) {
          j['evt'] == 'ERROR'
              ? c.completeError(StateError('${j['data']}'))
              : c.complete();
        } else if (j['evt'] == 'ERROR' && _ready?.isCompleted == false) {
          _ready!.completeError(StateError('${j['data']}'));
        }
    }
  }

  /// Forgets the connection; the next change reconnects.
  void _drop() {
    final s = _socket;
    _socket = null;
    _buffer.clear();
    _hasShown = false;
    if (_ready?.isCompleted == false) {
      _ready!.completeError(const SocketException('Discord closed'));
    }
    for (final c in _replies.values) {
      if (!c.isCompleted) c.completeError(const SocketException('closed'));
    }
    _replies.clear();
    s?.destroy();
    // A lost connection with something still to show: try again.
    if (s != null && _want != null && !_working) {
      _retry?.cancel();
      _retry = Timer(retryAfter, _work);
    }
  }
}
