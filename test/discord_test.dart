import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/engine/run_controller.dart';
import 'package:pomodice/models/preset.dart';
import 'package:pomodice/platform/discord.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A stand-in for the Discord app's IPC socket: answers the handshake and
/// records every activity it is sent (null for a clear).
class FakeDiscord {
  FakeDiscord._(this.server, this.path);

  static Future<FakeDiscord> start({String? at}) async {
    final path =
        at ??
        '${(await Directory.systemTemp.createTemp('discord')).path}'
            '/discord-ipc-0';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    return FakeDiscord._(server, path).._listen();
  }

  final ServerSocket server;
  final String path;
  final activities = <Map<String, Object?>?>[];
  final _changes = StreamController<void>.broadcast();
  var handshakes = 0;

  void _listen() => server.listen((s) {
    var buf = <int>[];
    s.listen((data) {
      buf = [...buf, ...data];
      while (buf.length >= 8) {
        final head = ByteData.sublistView(Uint8List.fromList(buf), 0, 8);
        final op = head.getUint32(0, Endian.little);
        final n = head.getUint32(4, Endian.little);
        if (buf.length < 8 + n) break;
        final j = jsonDecode(utf8.decode(buf.sublist(8, 8 + n))) as Map;
        buf = buf.sublist(8 + n);
        if (op == 0) {
          handshakes++;
          _reply(s, {'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}});
        } else if (j['cmd'] == 'SET_ACTIVITY') {
          final a = (j['args'] as Map)['activity'] as Map?;
          activities.add(a?.cast<String, Object?>());
          _reply(s, {'cmd': 'SET_ACTIVITY', 'nonce': j['nonce'], 'data': a});
          _changes.add(null);
        }
      }
    }, onError: (_) {}); // a client that hangs up
  });

  void _reply(Socket s, Map<String, Object?> j) {
    final body = utf8.encode(jsonEncode(j));
    final head = ByteData(8)
      ..setUint32(0, 1, Endian.little)
      ..setUint32(4, body.length, Endian.little);
    s.add([...head.buffer.asUint8List(), ...body]);
  }

  /// Waits until [count] activities have arrived.
  Future<void> received(int count) async {
    while (activities.length < count) {
      await _changes.stream.first.timeout(const Duration(seconds: 5));
    }
  }

  Future<void> close() => server.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the status reads the same in every time zone', () {
    final ends = DateTime.utc(2026, 12, 8, 19, 52, 30).toLocal();
    final a = DiscordActivity(phase: 'Focus', endsAt: ends);
    expect(a.details, 'Focus phase until 19:52 UTC');
    expect(
      (a.toJson()['timestamps'] as Map)['end'],
      ends.millisecondsSinceEpoch,
    );
    expect(
      const DiscordActivity(phase: 'Random phase').details,
      'Random phase · paused',
    );
    expect(const DiscordActivity(phase: 'Rest').toJson()['timestamps'], isNull);
  });

  test('looks for Discord in plain, Snap and Flatpak places', () {
    final paths = discordSocketPaths({'XDG_RUNTIME_DIR': '/run/user/1000'});
    expect(paths, contains('/run/user/1000/discord-ipc-0'));
    expect(paths, contains('/run/user/1000/snap.discord/discord-ipc-0'));
    expect(
      paths,
      contains('/run/user/1000/app/com.discordapp.Discord/discord-ipc-9'),
    );
  });

  test('one connection sends each change, then the clear', () async {
    final fake = await FakeDiscord.start();
    final d = DiscordPresence(socketPaths: [fake.path]);
    final ends = DateTime.now().add(const Duration(minutes: 5));
    d.set(DiscordActivity(phase: 'Focus', endsAt: ends));
    await fake.received(1);
    expect(fake.activities.last?['details'], startsWith('Focus phase until'));
    d.set(const DiscordActivity(phase: 'Focus')); // paused
    await fake.received(2);
    expect(fake.activities.last?['details'], 'Focus phase · paused');
    expect(fake.activities.last?['timestamps'], isNull);
    d.set(null);
    await fake.received(3);
    expect(fake.activities.last, isNull);
    expect(fake.handshakes, 1);
    await d.close();
    await fake.close();
  });

  test(
    'no Discord: nothing breaks, and it connects once Discord is there',
    () async {
      final dir = await Directory.systemTemp.createTemp('discord');
      final path = '${dir.path}/discord-ipc-0';
      final d = DiscordPresence(
        socketPaths: [path],
        retryAfter: const Duration(milliseconds: 100),
      );
      d.set(const DiscordActivity(phase: 'Focus'));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final fake = await FakeDiscord.start(at: path);
      await fake.received(1);
      expect(fake.activities.last?['details'], 'Focus phase · paused');
      await d.close();
      await fake.close();
    },
  );

  group('timer', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('pomodice/alerts'),
            (_) async => null,
          );
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<AppSettings> settings({bool on = true}) async {
      SharedPreferences.setMockInitialValues({'discordStatus': on});
      return AppSettings(await SharedPreferences.getInstance());
    }

    final preset = Preset(
      id: 'p',
      name: 'Work',
      steps: const [
        FixedPhase(label: 'Focus', seconds: 60),
        FixedPhase(label: 'Rest', seconds: 60),
      ],
    );

    test('start, pause, resume, skip and stop show on Discord', () async {
      final fake = await FakeDiscord.start();
      final s = await settings();
      final c = RunController(
        s,
        discord: DiscordPresence(socketPaths: [fake.path]),
      )..start(preset);
      await fake.received(1);
      expect(fake.activities.last?['details'], startsWith('Focus phase until'));
      expect(fake.activities.last?['timestamps'], isNotNull);
      c.togglePause();
      await fake.received(2);
      expect(fake.activities.last?['details'], 'Focus phase · paused');
      c.togglePause();
      await fake.received(3);
      expect(fake.activities.last?['timestamps'], isNotNull);
      c.skip();
      await fake.received(4);
      expect(fake.activities.last?['details'], startsWith('Rest phase until'));
      c.stop();
      await fake.received(5);
      expect(fake.activities.last, isNull);
      c.dispose();
      await fake.close();
    });

    test('turning the setting off clears the status', () async {
      final fake = await FakeDiscord.start();
      final s = await settings();
      final c = RunController(
        s,
        discord: DiscordPresence(socketPaths: [fake.path]),
      )..start(preset);
      await fake.received(1);
      s.discordStatus = false;
      await fake.received(2);
      expect(fake.activities.last, isNull);
      c.dispose();
      await fake.close();
    });

    test('off: Discord is never contacted', () async {
      final fake = await FakeDiscord.start();
      final s = await settings(on: false);
      final c = RunController(
        s,
        discord: DiscordPresence(socketPaths: [fake.path]),
      )..start(preset);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(fake.handshakes, 0);
      c.dispose();
      await fake.close();
    });
  });
}
