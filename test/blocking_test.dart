import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/app.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/data/backup.dart';
import 'package:pomodice/data/preset_store.dart';
import 'package:pomodice/engine/run_controller.dart';
import 'package:pomodice/engine/timer_run.dart';
import 'package:pomodice/models/preset.dart';
import 'package:pomodice/platform/app_blocker.dart';
import 'package:pomodice/ui/blocked_apps_screen.dart';
import 'package:pomodice/ui/steps_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records what would be blocked; lists a few apps.
class FakeBlocker implements BlockerBackend {
  final sent = <Set<String>>[];
  BlockerStatus current = const BlockerStatus(BlockerState.ready, 'Ready');

  @override
  Future<List<BlockableApp>> apps() async => const [
    BlockableApp(id: 'com.instagram.android', name: 'Instagram'),
    BlockableApp(id: 'com.google.android.youtube', name: 'YouTube'),
    BlockableApp(id: 'com.reddit.frontpage', name: 'Reddit'),
  ];

  @override
  Future<void> setBlocked(Set<String> ids) async => sent.add({...ids});

  @override
  Future<void> setUp() async {}

  @override
  Future<BlockerStatus> status() async => current;
}

const insta = BlockedApp(
  platform: 'android',
  id: 'com.instagram.android',
  name: 'Instagram',
);
const youtube = BlockedApp(
  platform: 'android',
  id: 'com.google.android.youtube',
  name: 'YouTube',
);
const reddit = BlockedApp(
  platform: 'android',
  id: 'com.reddit.frontpage',
  name: 'Reddit',
);
const firefox = BlockedApp(
  platform: 'linux',
  id: 'firefox_firefox',
  name: 'Firefox',
);

// Focus blocks YouTube; the Pomodoro group blocks Instagram (and Firefox
// on the computer) in all its phases; Long blocks nothing.
const preset = Preset(
  id: 'p',
  name: 'Study',
  repeat: 1,
  steps: [
    PhaseGroup(
      label: 'Pomodoro',
      repeat: 1,
      blockedApps: [insta, firefox],
      steps: [
        FixedPhase(label: 'Focus', seconds: 25, blockedApps: [youtube]),
        PhaseGroup(
          label: 'Deep',
          repeat: 1,
          blockedApps: [reddit],
          steps: [FixedPhase(label: 'Inner', seconds: 5)],
        ),
      ],
    ),
    FixedPhase(label: 'Long', seconds: 20),
  ],
);

void main() {
  test('blocked apps survive JSON, and old JSON has none', () {
    final back = Preset.fromJson(preset.toJson());
    final group = back.steps.first as PhaseGroup;
    expect(group.blockedApps, [insta, firefox]);
    expect(group.blockedApps.first.name, 'Instagram');
    expect(back.phases.first.blockedApps, [youtube]);
    expect(back.phases.last.blockedApps, isEmpty);
    expect(back.phases.last.toJson().containsKey('blockedApps'), isFalse);
    final old = Phase.fromJson({'kind': 'fixed', 'label': 'x', 'seconds': 5});
    expect(old.blockedApps, isEmpty);
    // Broken entries are skipped.
    final odd = Phase.fromJson({
      'kind': 'fixed',
      'seconds': 5,
      'blockedApps': [
        {'platform': 'android', 'id': ''},
        'nonsense',
        {'platform': 'android', 'id': 'a.b'},
      ],
    });
    expect(odd.blockedApps.map((a) => a.id), ['a.b']);
    expect(odd.blockedApps.single.name, 'a.b');
  });

  test('changing macros keeps the blocked apps', () {
    for (final p in [
      const FixedPhase(blockedApps: [insta]),
      const RandomPhase(blockedApps: [insta]),
      const MultiplyPhase(blockedApps: [insta]),
    ]) {
      final q = p.withMacros(startMacros: ['m'], endMacros: []);
      expect(q.blockedApps, [insta]);
      expect(q.runtimeType, p.runtimeType);
      expect(p.withBlockedApps([youtube]).blockedApps, [youtube]);
    }
  });

  test('a run blocks the phase\'s apps and every group\'s around it', () {
    final run = TimerRun(preset)..start();
    expect(run.blockedApps.toSet(), {insta, firefox, youtube});
    run.skip(); // Inner, in Deep inside Pomodoro
    expect(run.blockedApps.toSet(), {insta, firefox, reddit});
    run.skip(); // Long, outside the groups
    expect(run.blockedApps, isEmpty);
    run.skip();
    expect(run.finished, isTrue);
    expect(run.blockedApps, isEmpty);
  });

  testWidgets('the running timer sends this device\'s blocked apps', (
    tester,
  ) async {
    final fake = FakeBlocker();
    final before = blocker;
    blocker = fake;
    addTearDown(() => blocker = before);
    SharedPreferences.setMockInitialValues({});
    final runs = RunController(
      AppSettings(await SharedPreferences.getInstance()),
    );
    addTearDown(runs.dispose);
    final ids = {insta.id, youtube.id};
    runs.start(preset);
    expect(fake.sent, [ids]); // Firefox is the computer's
    runs.togglePause();
    expect(fake.sent.length, 1, reason: 'paused still blocks; unchanged');
    runs.togglePause();
    runs.skip();
    expect(fake.sent.last, {insta.id, reddit.id});
    runs.skip();
    expect(fake.sent.last, isEmpty);
    runs.start(preset);
    expect(fake.sent.last, ids);
    runs.stop();
    expect(fake.sent.last, isEmpty);
  });

  test(
    'restoring keeps this device\'s blocked apps where the backup has none',
    () {
      // The backup came from the computer: Firefox, no phone apps.
      const fromComputer = Preset(
        id: 'p',
        name: 'Study',
        steps: [
          PhaseGroup(
            label: 'Pomodoro',
            blockedApps: [firefox],
            steps: [
              FixedPhase(label: 'Focus', seconds: 25),
              PhaseGroup(
                label: 'Deep',
                steps: [FixedPhase(label: 'Inner', seconds: 5)],
              ),
            ],
          ),
          FixedPhase(label: 'Long', seconds: 20, blockedApps: [reddit]),
        ],
      );
      final out = keepBlockedApps([fromComputer], [preset], 'android').single;
      final group = out.steps.first as PhaseGroup;
      expect(group.blockedApps, [firefox, insta]);
      expect(out.phases[0].blockedApps, [youtube]);
      expect((group.steps[1] as PhaseGroup).blockedApps, [reddit]);
      // The backup's own phone apps win.
      expect(out.phases.last.blockedApps, [reddit]);
      // Other timers, and no platform, are left alone.
      expect(
        keepBlockedApps([fromComputer], [preset], null).single,
        same(fromComputer),
      );
    },
  );

  testWidgets('apps a group blocks are ticked and greyed out in its phases', (
    tester,
  ) async {
    final fake = FakeBlocker();
    final before = blocker;
    blocker = fake;
    addTearDown(() => blocker = before);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    final runs = RunController(settings);
    addTearDown(runs.dispose);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AppScope(
        settings: settings,
        store: PresetStore(prefs),
        runs: runs,
        child: MaterialApp(
          home: GroupEditorScreen(
            initial: preset.steps.first as PhaseGroup,
            color: Colors.blue,
            startsTimer: true,
            inheritedBlocks: const [(group: 'Main', app: reddit)],
          ),
        ),
      ),
    );
    // The group's own row: its apps, and Reddit from the group around it.
    expect(find.text('Blocked apps in this group'), findsOneWidget);
    expect(
      find.text('Instagram\nFrom Main: Reddit\n1 more on your computer'),
      findsOneWidget,
    );

    // Open Focus: Instagram and Reddit come from groups; YouTube is its own.
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();
    expect(find.text('Edit phase'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Blocked apps'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('YouTube\nFrom Main and Pomodoro: Reddit, Instagram'),
      findsOneWidget,
    );
    await tester.tap(find.text('Blocked apps'));
    await tester.pumpAndSettle();

    CheckboxListTile tile(String name) => tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text(name),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(tile('Instagram').value, isTrue);
    expect(tile('Instagram').onChanged, isNull, reason: 'greyed out');
    expect(find.text('Blocked by Pomodoro'), findsOneWidget);
    expect(tile('Reddit').value, isTrue);
    expect(tile('Reddit').onChanged, isNull);
    expect(find.text('Blocked by Main'), findsOneWidget);
    expect(tile('YouTube').value, isTrue);
    expect(tile('YouTube').onChanged, isNotNull);

    // Tapping a greyed out one changes nothing.
    await tester.tap(find.text('Instagram'));
    await tester.pump();
    expect(tile('Instagram').value, isTrue);

    // Unticks YouTube and saves.
    await tester.tap(find.text('YouTube'));
    await tester.pump();
    expect(tile('YouTube').value, isFalse);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('None\nFrom Main and Pomodoro: Reddit, Instagram'),
      findsOneWidget,
    );
  });

  testWidgets('the picker keeps other devices\' apps and adds new ones', (
    tester,
  ) async {
    final fake = FakeBlocker()
      ..current = const BlockerStatus(
        BlockerState.needsSetup,
        'Turn it on',
        action: 'Open Accessibility',
      );
    final before = blocker;
    blocker = fake;
    addTearDown(() => blocker = before);
    List<BlockedApp>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<List<BlockedApp>>(
                MaterialPageRoute(
                  builder: (_) => const BlockedAppsScreen(
                    selected: [firefox],
                    inherited: [],
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Turn it on'), findsOneWidget);
    expect(find.text('Open Accessibility'), findsOneWidget);
    expect(find.text('Firefox'), findsNothing, reason: 'computer only');
    await tester.tap(find.text('Reddit'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, [firefox, reddit]);
    expect(result!.last.name, 'Reddit');
  });
}
