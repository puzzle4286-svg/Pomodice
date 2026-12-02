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
    expect(s.macroTiming, AlertTiming.start);
    s.macroTiming = AlertTiming.end;
    s.reload();
    expect(s.macroTiming, AlertTiming.end);
    expect(s.toBackup().containsKey('macros'), isTrue);
    s.deleteMacro(m.id);
    expect(s.macroById(m.id), isNull);
  });

  Preset work(String a, String b) => Preset(
    id: 'p',
    name: 'Work',
    phases: [
      FixedPhase(label: 'Focus', macro: a, seconds: 60),
      FixedPhase(label: 'Rest', macro: b, seconds: 60),
      const FixedPhase(label: 'Idle', seconds: 60),
    ],
  );

  test('at phase start, each phase fires its macro as it starts', () async {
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
    c.stop(); // No end events in start mode.
    expect(sent, hasLength(3));
    c.dispose();
  });

  test('at phase end, macros fire as their phase ends or stops', () async {
    final s = await settings();
    s.macroTiming = AlertTiming.end;
    s.addMacro(const Macro(id: 'focus', name: 'focus', macroName: 'focus'));
    s.addMacro(const Macro(id: 'note', name: 'note', macroName: 'note'));
    final c = RunController(s)..start(work('focus', 'note'));
    expect(sent, isEmpty);
    c.skip(); // Focus ends.
    expect(sent.single['event'], 'end');
    expect(sent.single['phase'], 'Focus');
    expect(sent.single['next'], 'Rest');
    c.stop(); // Rest ends by stopping.
    expect(sent, hasLength(2));
    expect(sent.last['phase'], 'Rest');
    expect(sent.last['next'], '');
    c.dispose();
  });

  test('Off fires nothing', () async {
    final s = await settings();
    s.macroTiming = AlertTiming.off;
    s.addMacro(const Macro(id: 'focus', name: 'focus', macroName: 'focus'));
    final c = RunController(s)..start(work('focus', 'focus'));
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
        phases: [
          FixedPhase(label: 'Active', macro: focus.id, seconds: 1500),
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
}
