import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/engine/run_controller.dart';
import 'package:pomodice/models/macro.dart';
import 'package:pomodice/models/preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, String>> sent;

  setUp(() {
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('pomodice/alerts'), (
          call,
        ) async {
          if (call.method == 'sendMacro') {
            final a = call.arguments as Map;
            expect(a['action'], macroAction);
            sent.add(Map<String, String>.from(a['extras'] as Map));
          }
          return null;
        });
  });

  Future<AppSettings> settings() async {
    SharedPreferences.setMockInitialValues({});
    return AppSettings(await SharedPreferences.getInstance());
  }

  test('macros are saved, reloaded and backed up', () async {
    final s = await settings();
    final m = s.addMacro(
      Macro(id: 'Signal note', name: 'Signal note', macroName: 'Signal note'),
    );
    s.reload();
    expect(s.macroById(m.id)?.name, 'Signal note');
    expect(s.toBackup().containsKey('macros'), isTrue);
    s.deleteMacro(m.id);
    expect(s.macroById(m.id), isNull);
  });

  Preset work(
    String a,
    String b, {
    List<String> endA = const [],
    List<String> endB = const [],
  }) => Preset(
    id: 'p',
    name: 'Work',
    steps: [
      FixedPhase(
        label: 'Focus',
        startMacros: [if (a.isNotEmpty) a],
        endMacros: endA,
        seconds: 60,
      ),
      FixedPhase(
        label: 'Rest',
        startMacros: [if (b.isNotEmpty) b],
        endMacros: endB,
        seconds: 60,
      ),
      const FixedPhase(label: 'Idle', seconds: 60),
    ],
  );

  test('start macros fire as their phase starts', () async {
    final s = await settings();
    s.addMacro(const Macro(id: 'focus', name: 'focus', macroName: 'focus'));
    s.addMacro(const Macro(id: 'note', name: 'note', macroName: 'note'));
    final c = RunController(s)..start(work('focus', 'note'));
    expect(sent, hasLength(1));
    expect(sent.last['macro'], 'focus');
    expect(sent.last['event'], 'start');
    expect(sent.last['phase'], 'Focus');
    expect(sent.last['next'], 'Rest');
    expect(sent.last['seconds'], '60');

    c.skip(); // Rest starts.
    expect(sent, hasLength(2));
    expect(sent.last['macro'], 'note');

    c.skip(); // Idle (no macro) starts.
    c.skip(); // Focus again, round 2.
    expect(sent, hasLength(3));
    expect(sent.last['round'], '2');
    c.stop(); // Focus has no end macros.
    expect(sent, hasLength(3));
    c.dispose();
  });

  test('end macros fire as their phase ends, is skipped or stops', () async {
    final s = await settings();
    for (final id in ['on', 'off', 'note']) {
      s.addMacro(Macro(id: id, macroName: id));
    }
    final c = RunController(s)
      ..start(work('on', '', endA: ['off', 'note'], endB: ['note']));
    expect(sent.single['macro'], 'on');
    c.skip(); // Focus ends: both its end macros, in order.
    expect(sent, hasLength(3));
    expect([sent[1]['macro'], sent[2]['macro']], ['off', 'note']);
    expect(sent[1]['event'], 'end');
    expect(sent[1]['phase'], 'Focus');
    expect(sent[1]['next'], 'Rest');
    c.stop(); // Rest ends by stopping.
    expect(sent, hasLength(4));
    expect(sent.last['phase'], 'Rest');
    expect(sent.last['next'], '');
    c.dispose();
  });

  test('a phase without macros fires nothing', () async {
    final s = await settings();
    s.addMacro(const Macro(id: 'focus', name: 'focus', macroName: 'focus'));
    final c = RunController(s)..start(work('', ''));
    c.skip();
    c.stop();
    expect(sent, isEmpty);
    c.dispose();
  });

  test('a Curbox macro turns focus on for its phase and off after', () async {
    final curbox = <(String, Map)>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('pomodice/curbox'), (
          call,
        ) async {
          curbox.add((call.method, call.arguments as Map));
          return 'OK';
        });
    final s = await settings();
    final focus = s.addMacro(
      const Macro(
        id: 'cb',
        name: 'Curbox focus',
        kind: MacroKind.curbox,
        curboxGroup: 'g1',
        curboxGroupName: 'Test group',
      ),
    );
    s.reload();
    expect(s.macroById('cb')?.kind, MacroKind.curbox);
    expect(s.macroById('cb')?.curboxGroupName, 'Test group');

    final c = RunController(s);
    final before = DateTime.now();
    c.start(
      Preset(
        id: 'p',
        name: 'Curbox Pomodoro',
        steps: [
          FixedPhase(label: 'Active', startMacros: [focus.id], seconds: 1500),
          const FixedPhase(label: 'Passive', seconds: 300),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(curbox, hasLength(1));
    expect(curbox.last.$1, 'start');
    expect(curbox.last.$2['group'], 'g1');
    final ends = DateTime.fromMillisecondsSinceEpoch(
      curbox.last.$2['endsAt'] as int,
    );
    expect(ends.difference(before).inSeconds, inInclusiveRange(1499, 1501));
    expect(sent, isEmpty); // no broadcast for Curbox macros

    c.skip(); // Active ends → focus off; Passive has no macro.
    await Future<void>.delayed(Duration.zero);
    expect(curbox, hasLength(2));
    expect(curbox.last.$1, 'stop');
    expect(curbox.last.$2['group'], 'g1');

    c.skip(); // Passive ends, Active starts again.
    await Future<void>.delayed(Duration.zero);
    expect(curbox.last.$1, 'start');

    c.stop(); // Stopping ends Active → focus off.
    await Future<void>.delayed(Duration.zero);
    expect(curbox.last.$1, 'stop');
    c.dispose();
  });

  test('macros saved before labels and Curbox actions still load', () {
    final note = Macro.fromJson({'id': 'a', 'name': 'Signal note'})!;
    expect(note.kind, MacroKind.broadcast);
    expect(note.macroName, 'Signal note');
    final focus = Macro.fromJson({
      'id': 'b',
      'name': 'Curbox focus',
      'kind': 'curboxFocus',
      'curboxGroup': 'g1',
    })!;
    expect(focus.kind, MacroKind.curbox);
    expect(focus.curboxAction, CurboxAction.focus);
    final reels = Macro.fromJson(
      const Macro(
        id: 'c',
        kind: MacroKind.curbox,
        curboxAction: CurboxAction.reelBlocker,
        curboxEnable: false,
      ).toJson(),
    )!;
    expect(reels.curboxAction, CurboxAction.reelBlocker);
    expect(reels.curboxEnable, isFalse);
    expect(reels.displayName, 'Reel blocker off');
    expect(reels.summary, 'Curbox · Reel blocker · off');
  });

  test('the label is only shown; the macro name is what is sent', () async {
    final s = await settings();
    s.addMacro(
      const Macro(id: 'n', name: 'Note to self', macroName: 'Signal note'),
    );
    expect(s.macroById('n')?.displayName, 'Note to self');
    final c = RunController(s)..start(work('n', 'n'));
    expect(sent.single['macro'], 'Signal note');
    c.dispose();
  });

  test('a Curbox switch is set for its phase and put back after', () async {
    final calls = <Map>[];
    // Curbox's state: the grayscale group starts off.
    var on = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('pomodice/curbox'), (
          call,
        ) async {
          final a = call.arguments as Map;
          calls.add(a);
          final was = on;
          on = a['enable'] as bool;
          return {'answer': 'OK', 'was': was};
        });
    final s = await settings();
    s.addMacro(
      const Macro(
        id: 'gray',
        kind: MacroKind.curbox,
        curboxAction: CurboxAction.grayscale,
        curboxGroup: 'g2',
        curboxGroupName: 'Evening',
      ),
    );
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    // Focus and Rest both use it: on for both, back off after Rest.
    final c = RunController(s)..start(work('gray', 'gray'));
    await settle();
    expect(on, isTrue);
    expect(calls.single['command'], 'SET_GRAYSCALE_GROUP');
    expect(calls.single['target'], 'g2');
    expect(calls.single['listKind'], 'GRAYSCALE_GROUPS');
    c.skip(); // Focus → Rest: put back (off), then on again
    await settle();
    await settle();
    expect(on, isTrue);
    c.skip(); // Rest → Idle: off
    await settle();
    await settle();
    expect(on, isFalse);

    // Already on before: left on afterwards.
    on = true;
    calls.clear();
    c.start(work('gray', ''));
    await settle();
    c.skip();
    await settle();
    await settle();
    expect(on, isTrue);
    expect(calls, hasLength(1)); // only the set; nothing to put back
    c.dispose();
  });

  test('every macro call is logged, newest last and capped', () async {
    final s = await settings();
    s.addMacro(
      const Macro(id: 'n', name: 'Note to self', macroName: 'Signal note'),
    );
    final c = RunController(s)..start(work('n', ''));
    await Future<void>.delayed(Duration.zero);
    final e = s.macroLog.single;
    expect(e.macro, 'Note to self');
    expect(e.answer, 'Sent');
    expect(e.phase, 'Focus');
    expect(e.timer, 'Work');
    s.reload();
    expect(s.macroLog, hasLength(1)); // kept across restarts
    expect(s.toBackup().containsKey('macroLog'), isFalse);
    for (var i = 0; i < AppSettings.macroLogSize + 5; i++) {
      s.logMacro(
        MacroLogEntry(at: DateTime.now(), macro: '$i', what: '', answer: ''),
      );
    }
    expect(s.macroLog, hasLength(AppSettings.macroLogSize));
    expect(s.macroLog.last.macro, '${AppSettings.macroLogSize + 4}');
    s.clearMacroLog();
    expect(s.macroLog, isEmpty);
    c.dispose();
  });

  test('a Curbox switch at a phase end is set and stays', () async {
    final calls = <Map>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('pomodice/curbox'), (
          call,
        ) async {
          calls.add(call.arguments as Map);
          return {'answer': 'OK', 'was': true};
        });
    final s = await settings();
    s.addMacro(
      const Macro(
        id: 'reels',
        kind: MacroKind.curbox,
        curboxAction: CurboxAction.reelBlocker,
        curboxEnable: false,
      ),
    );
    final c = RunController(s)..start(work('', '', endA: ['reels']));
    c.skip(); // Focus ends: reel blocker off.
    await Future<void>.delayed(Duration.zero);
    c.skip(); // Rest ends: nothing put back.
    c.stop();
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(1));
    expect(calls.single['command'], 'SET_REEL_BLOCKER');
    expect(calls.single['enable'], isFalse);
    c.dispose();
  });

  test(
    'on a computer, command macros run and phone macros are skipped',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final dir = await Directory.systemTemp.createTemp('pomodice');
      addTearDown(() => dir.delete(recursive: true));
      final out = File('${dir.path}/log');
      final s = await settings();
      s.addMacro(
        Macro(
          id: 'cmd',
          kind: MacroKind.command,
          command:
              'echo "\$POMODICE_EVENT \$POMODICE_PHASE \$POMODICE_NEXT" >> ${out.path}',
        ),
      );
      s.addMacro(const Macro(id: 'phone', macroName: 'phone'));
      final c = RunController(s)..start(work('cmd', 'phone', endA: ['cmd']));
      c.skip(); // Focus ends (cmd), Rest starts (phone: skipped here).
      for (var i = 0; i < 50 && s.macroLog.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(sent, isEmpty);
      // They run side by side, so either may finish first.
      expect(
        out.readAsLinesSync(),
        unorderedEquals(['start Focus Rest', 'end Focus Rest']),
      );
      expect(s.macroLog.map((e) => e.answer), ['Done', 'Done']);
      expect(s.macroLog.map((e) => e.what), contains('Command at phase start'));
      c.dispose();
    },
    skip: Platform.isWindows,
  );
}
