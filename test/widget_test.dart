import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/app/app.dart';
import 'package:pomodice/app/settings.dart';
import 'package:pomodice/data/preset_store.dart';
import 'package:pomodice/engine/timer_run.dart';
import 'package:pomodice/data/sound_files.dart';
import 'package:pomodice/models/preset.dart';
import 'package:pomodice/platform/app_icon.dart';
import 'package:pomodice/platform/home_widget.dart';
import 'package:pomodice/ui/home_screen.dart';
import 'package:pomodice/ui/vibration_recorder.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

Future<void> pumpApp(WidgetTester tester, Size size) async {
  SharedPreferences.setMockInitialValues({'presets': legacyPresetsJson()});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    PomodiceApp(settings: AppSettings(prefs), store: PresetStore(prefs)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tiny desktop window: timer is only the ring', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await pumpApp(tester, const Size(200, 200));
    // Home lays itself out small (no scaling) with a small add button.
    expect(find.text('Random focus'), findsOneWidget);
    expect(find.text('New timer'), findsNothing);
    expect(find.byTooltip('New timer (Ctrl+N)'), findsOneWidget);
    await tester.tap(find.text('Random focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Stop'), findsNothing);
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Focus'), findsOneWidget);
    // Clicking the ring pauses.
    await tester.tap(find.text('Focus'));
    await tester.pump();
    // One visible pause icon (the round line keeps a hidden twin).
    expect(
      tester
          .widgetList<Visibility>(
            find.ancestor(
              of: find.byIcon(Icons.pause_rounded),
              matching: find.byType(Visibility),
            ),
          )
          .where((v) => v.visible),
      hasLength(1),
    );
    expect(find.text('Round 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Random focus'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop: card grid, right-click menu, two columns, Escape', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1280, 800));
    // Both example cards sit side by side.
    expect(
      tester.getTopLeft(find.text('Random focus')).dy,
      tester.getTopLeft(find.text('Dice drill')).dy,
    );

    // Right-click opens the actions menu; Duplicate adds a copy.
    await tester.tap(find.text('Dice drill'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(find.text('Dice drill copy'), findsOneWidget);

    // Drag the copy onto the first card to move it there.
    final handle = find.descendant(
      of: find.ancestor(
        of: find.text('Dice drill copy'),
        matching: find.byType(PresetCard),
      ),
      matching: find.byIcon(Icons.drag_indicator),
    );
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(tester.getCenter(find.text('Random focus')));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Dice drill copy')).dx,
      lessThan(tester.getTopLeft(find.text('Random focus')).dx),
    );

    // Settings in two columns; Escape goes back.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Alerts')).dy,
      tester.getTopLeft(find.text('Theme')).dy,
    );
    expect(
      find.textContaining('no effect on desktop'),
      findsNothing,
    ); // test runs as Android
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsNothing);

    // Timer editor: details left, phases right.
    await tester.longPress(find.text('Random focus'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Phases')).dx,
      greaterThan(tester.getTopRight(find.text('Rounds')).dx),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Edit timer'), findsNothing);
  });

  testWidgets('minimal mode shows only phase, number and buttons', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'minimal': true,
      'presets': legacyPresetsJson(),
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      PomodiceApp(settings: AppSettings(prefs), store: PresetStore(prefs)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Random focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Focus'), findsOneWidget);
    expect(find.text('Phase 1 of 2'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+:\d\d:\d\d$')), findsNothing);
    expect(find.text('Round 1'), findsOneWidget);
    expect(
      find.byType(CustomPaint).evaluate().where((e) {
        final w = e.widget as CustomPaint;
        return w.painter.runtimeType.toString() == '_RingPainter';
      }),
      isEmpty,
    );
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
  });

  for (final size in const [Size(390, 844), Size(900, 408), Size(1280, 800)]) {
    testWidgets('home, editor, phase sheet and timer fit at $size', (
      tester,
    ) async {
      await pumpApp(tester, size);
      expect(find.text('Random focus'), findsOneWidget);
      expect(find.text('Dice drill'), findsOneWidget);

      // Editor and a phase sheet.
      await tester.longPress(find.text('Dice drill'));
      await tester.pumpAndSettle();
      expect(find.text('Edit timer'), findsOneWidget);
      await tester.tap(find.text('Warm up'));
      await tester.pumpAndSettle();
      expect(find.text('Edit phase'), findsOneWidget);
      expect(find.textContaining('2d20 + 1d5'), findsWidgets);
      expect(find.text('d100'), findsNothing);
      expect(find.text('Plus a flat number'), findsNothing);
      await tester.ensureVisible(find.text('d20'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('d20'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3d20 + 1d5'), findsWidgets);
      await tester.ensureVisible(find.text('Multiply'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Multiply'));
      await tester.pumpAndSettle();
      // Content stays at the top whatever the type.
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byType(SegmentedButton<PhaseKind>)).dy;
      for (final kind in ['Fixed', 'Random', 'Multiply']) {
        await tester.tap(find.text(kind).first);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byType(SegmentedButton<PhaseKind>)).dy,
          top,
        );
      }
      await tester.pageBack(); // back = cancel
      await tester.pumpAndSettle();
      expect(find.text('Edit timer'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Edit timer'), findsNothing);
      // Start a timer.
      await tester.tap(find.text('Random focus'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Focus'), findsWidgets);
      expect(find.text('Pause'), findsOneWidget);
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(find.text('Resume'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pump();
      expect(find.text('Break'), findsWidgets);
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.text('Pomodice'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tiny window in minimal mode: text is centred', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    SharedPreferences.setMockInitialValues({
      'minimal': true,
      'presets': legacyPresetsJson(),
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(300, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      PomodiceApp(settings: AppSettings(prefs), store: PresetStore(prefs)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Random focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Pause'), findsNothing);
    final c = tester.getCenter(find.text('Phase 1 of 2'));
    expect(c.dx, closeTo(150, 2));
    expect(c.dy, closeTo(200, 40));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('P toggles the pin, except while typing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await pumpApp(tester, const Size(1280, 800));
    final settings = tester
        .widget<PomodiceApp>(find.byType(PomodiceApp))
        .settings;
    expect(settings.alwaysOnTop, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(settings.alwaysOnTop, isTrue);
    // On another screen too.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(settings.alwaysOnTop, isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Typing in a field: no toggle.
    await tester.tap(find.text('New timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(settings.alwaysOnTop, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('fresh install starts with Showcase Timer and Study Timer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      PomodiceApp(settings: AppSettings(prefs), store: PresetStore(prefs)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Showcase Timer'), findsOneWidget);
    expect(find.text('Study Timer'), findsOneWidget);
    expect(find.text('2 timers'), findsOneWidget);
    // Both have an endless group, so both show Curfinity, and an endless
    // group's chip reads just "∞".
    expect(find.byTooltip('Has an endless group'), findsOneWidget);
    expect(find.byTooltip('Endless'), findsOneWidget);
    expect(find.textContaining('× ∞', findRichText: true), findsNothing);
    expect(
      find.textContaining('LOCK IN · ∞', findRichText: true),
      findsOneWidget,
    );
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('edit timer has a delete button at $size', (tester) async {
      await pumpApp(tester, size);
      await tester.longPress(find.text('Dice drill'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Delete timer'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Delete timer'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Dice drill?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.text('Edit timer'), findsNothing);
      expect(find.text('Dice drill'), findsNothing);
      expect(find.text('Random focus'), findsOneWidget);
    });
  }

  testWidgets('new timers have no delete button', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.text('New timer'));
    await tester.pumpAndSettle();
    expect(find.text('Delete timer'), findsNothing);
  });

  testWidgets('a timer always has at least one phase', (tester) async {
    await pumpApp(tester, const Size(1280, 800));
    // New timer with a name but no phases can't be saved.
    await tester.tap(find.text('New timer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Empty');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Add at least one phase.'), findsOneWidget);
    expect(find.text('New timer'), findsWidgets); // still in the editor
    await tester.pageBack();
    await tester.pumpAndSettle();
    if (find.text('Discard').evaluate().isNotEmpty) {
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
    }

    // Dice drill: delete one phase, then the last one is kept.
    await tester.longPress(find.text('Dice drill'));
    await tester.pumpAndSettle();
    Future<void> delete(String phase) async {
      await tester.tap(find.text(phase), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
    }

    await delete('Hold');
    expect(find.text('Delete Hold?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Hold'), findsNothing);
    await delete('Warm up');
    expect(find.textContaining('needs at least one phase'), findsOneWidget);
    expect(find.text('Warm up'), findsOneWidget);
  });

  testWidgets('tapping anywhere on the timer pauses and resumes', (
    tester,
  ) async {
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.text('Random focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Pause'), findsOneWidget);
    // An empty spot well away from the buttons and the ring's text.
    await tester.tapAt(const Offset(20, 120));
    await tester.pump();
    expect(find.text('Resume'), findsOneWidget);
    await tester.tapAt(const Offset(20, 120));
    await tester.pump();
    expect(find.text('Pause'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
  });

  testWidgets('swipe duplicates and deletes timers and phases', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    // Right: duplicate.
    await tester.drag(find.text('Random focus'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Random focus copy'), findsOneWidget);
    // Left: asks first; Cancel keeps it.
    await tester.drag(find.text('Random focus copy'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Delete Random focus copy?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Random focus copy'), findsOneWidget);
    await tester.drag(find.text('Random focus copy'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Random focus copy'), findsNothing);
    expect(find.byType(PopupMenuButton), findsNothing);

    // Phases in the editor.
    await tester.longPress(find.text('Random focus'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Break'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Break'), findsNWidgets(2));
    await tester.drag(find.text('Break').last, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Delete Break?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Break'), findsOneWidget);
    expect(find.byTooltip('Duplicate'), findsNothing);
  });

  testWidgets('global and per-phase sound selection', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    // Global sound in Settings.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Default sound'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Chime · phases'), findsOneWidget);
    await tester.tap(find.text('Default sound'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gong'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gong · phases'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Per-phase override, then back to Default.
    await tester.longPress(find.text('Random focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Break'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sound at the end'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Default (Gong)'), findsOneWidget);
    await tester.tap(find.text('Sound at the end'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bell'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Bell'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Break'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sound at the end'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bell'), findsOneWidget);
    await tester.tap(find.text('Sound at the end'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
    // Picking Gong by name keeps Gong even though it is the default.
    await tester.tap(find.text('Gong').last);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Gong'), findsOneWidget);
    await tester.tap(find.text('Sound at the end'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Default (Gong)'), findsOneWidget);
  });

  testWidgets('global and per-phase vibration selection', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Default vibration'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Double · phases'), findsOneWidget);
    await tester.ensureVisible(find.text('Default vibration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default vibration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Long · phases'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Random focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Break'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Vibration at the end'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Default (Long)'), findsOneWidget);
    await tester.tap(find.text('Vibration at the end'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heartbeat'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Heartbeat'), findsOneWidget);
  });

  testWidgets('settings adds and rearranges sounds; phases only pick', (
    tester,
  ) async {
    final files = MemorySoundFiles()
      ..next = (name: 'Birds.mp3', bytes: Uint8List.fromList([1]));
    soundFiles = files;
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Default sound'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Default sound'));
    await tester.pumpAndSettle();

    // Add from a file, with a name.
    await tester.tap(find.text('Add sound'));
    await tester.pumpAndSettle();
    expect(find.text('Name this sound'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Robin');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Robin'), findsOneWidget);
    expect(files.files, hasLength(1));

    // Drag Robin (last) to the top.
    final handles = find.byIcon(Icons.drag_handle);
    expect(handles, findsNWidgets(6));
    await tester.timedDrag(
      handles.last,
      const Offset(0, -400),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();
    double y(String t) => tester.getTopLeft(find.text(t).last).dy;
    expect(y('Robin'), lessThan(y('Chime')));

    // Rename it.
    await tester.tap(find.byTooltip('Edit Robin'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Wren');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wren'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wren · phases'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The phase picker uses the same order, without editing.
    await tester.longPress(find.text('Random focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Break'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sound at the end'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Default (Wren)'), findsOneWidget);
    await tester.tap(find.text('Sound at the end'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNothing);
    expect(find.text('Add sound'), findsNothing);
    expect(y('Wren'), lessThan(y('Chime')));
    expect(y('None'), lessThan(y('Wren')));
  });

  testWidgets('settings records a vibration, capped at 5 seconds', (
    tester,
  ) async {
    final clock = _FakeStopwatch();
    recorderClock = () => clock;
    addTearDown(() => recorderClock = Stopwatch.new);
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Default vibration'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Default vibration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default vibration'));
    await tester.pumpAndSettle();
    expect(find.text('Vibrations are limited to 5 seconds.'), findsOneWidget);
    await tester.tap(find.text('New vibration'));
    await tester.pumpAndSettle();

    final pad = find.text('Hold');
    expect(find.textContaining('starts with your first press'), findsOneWidget);
    // Buzz 1 s, pause 1 s, then hold well past the limit.
    var g = await tester.startGesture(tester.getCenter(pad));
    clock.ms = 1000;
    await tester.pump(const Duration(milliseconds: 40));
    await g.up();
    // The countdown keeps going while the pad is let go.
    clock.ms = 1500;
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.text('3.5 s left'), findsOneWidget);
    clock.ms = 2000;
    g = await tester.startGesture(tester.getCenter(pad));
    clock.ms = 9000;
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.text('Time is up'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(find.text('Full'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Knock');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Knock'), findsOneWidget);
    expect(find.byTooltip('Edit Knock'), findsOneWidget);

    final s = AppScope.of(tester.element(find.text('Knock'))).settings;
    expect(s.vibrations.last.pattern, [0, 1000, 1000, 3000]);
  });

  testWidgets('settings switches timer shape; app icon follows style', (
    tester,
  ) async {
    final icons = _FakeAppIcons();
    appIconService = icons;
    addTearDown(() => appIconService = const AndroidAppIconService());
    await pumpApp(tester, const Size(390, 844));
    final s = AppScope.of(tester.element(find.byType(HomeScreen))).settings;
    syncAppIconWithStyle(s, () => s.style.name);
    await tester.pump();
    expect(icons.icon, AppIconChoice.flat);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('app icon follows the style'), findsOneWidget);
    await tester.tap(find.text('Neon'));
    await tester.pump();
    expect(icons.icon, AppIconChoice.neon);
    expect(find.byType(SnackBar), findsNothing);

    expect(s.timerShape, TimerShape.rounded);
    await tester.scrollUntilVisible(
      find.text('Circle'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Circle'));
    await tester.pump();
    expect(s.timerShape, TimerShape.circle);
    expect(s.toBackup()['timerShape'], 'circle');
  });

  testWidgets('widget buttons run a timer without the timer screen', (
    tester,
  ) async {
    await pumpApp(tester, const Size(390, 844));
    final scope = AppScope.of(tester.element(find.byType(HomeScreen)));
    final store = scope.store, runs = scope.runs;
    final focus = store.presets.firstWhere((p) => p.name == 'Random focus');
    final drill = store.presets.firstWhere((p) => p.name == 'Dice drill');
    void press(Map<String, Object?> c) => widgetCommand(store, runs, c);

    // Start: the run begins at once; the app shows it when it is open.
    press({'action': 'start', 'presetId': focus.id});
    expect(runs.run?.preset.id, focus.id);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pause'), findsOneWidget);

    // Start again: left running. Pause and skip work from the widget.
    final run = runs.run;
    press({'action': 'start', 'presetId': focus.id});
    expect(runs.run, same(run));
    press({'action': 'pause'});
    expect(runs.run!.paused, isTrue);
    press({'action': 'skip'});
    expect(runs.run!.current!.index, 1);
    press({'action': 'pause'});
    expect(runs.run!.paused, isFalse);

    // Another timer replaces it, and its screen follows.
    press({'action': 'start', 'presetId': drill.id});
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(runs.run?.preset.id, drill.id);
    expect(find.text('Warm up'), findsWidgets);
    expect(find.text('Stop'), findsOneWidget);

    // Stop closes the screen; unknown timers are ignored.
    press({'action': 'stop'});
    await tester.pumpAndSettle();
    expect(runs.run, isNull);
    expect(find.text('Stop'), findsNothing);
    press({'action': 'start', 'presetId': 'gone'});
    expect(runs.run, isNull);
  });

  test('widget data: first phase, counter and countdown', () {
    final p = legacyExamples().first;
    final presets = jsonDecode(presetsJson([p])) as List;
    expect(presets.single['phase'], 'Focus');
    final run = TimerRun(p)..start();
    final j = jsonDecode(runJson(run)) as Map;
    expect(j['phase'], 'Focus');
    expect(j['count'], 'Phase 1 of 2');
    expect(j['round'], 'Round 1');
    expect(j['total'], greaterThan(0));
    expect(j['endsAt'], greaterThan(0));
    // Top level: no group; what was rolled stays in the app.
    expect(j['group'], '');
    expect(j.containsKey('detail'), isFalse);
    expect(j['next'], everyElement(isNot(contains(' · '))));
    // Looping: the next three wrap round to the first phase.
    expect((j['next'] as List).length, 3);
    run.pause();
    expect((jsonDecode(runJson(run)) as Map)['remaining'], greaterThan(0));
  });

  testWidgets('permissions page opens from settings', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    // Fake the Android side.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('pomodice/alerts'),
      (call) async => call.method == 'permissions'
          ? {
              'notifications': false,
              'battery': true,
              'appBlocking': true,
              'vibrate': true,
              'background': true,
              'wakeLock': true,
            }
          : null,
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Permissions'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Permissions'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Not allowed'), findsOneWidget);
    expect(find.text('Allowed'), findsWidgets);
  });

  test('old sound settings migrate to one choice', () async {
    Future<AlertTiming> timing(Map<String, Object> v) async {
      SharedPreferences.setMockInitialValues(v);
      return AppSettings(await SharedPreferences.getInstance()).soundTiming;
    }

    expect(await timing({}), AlertTiming.end);
    expect(await timing({'sound': false}), AlertTiming.off);
    expect(await timing({'soundAtStart': true}), AlertTiming.start);
    expect(
      await timing({'soundTiming': 'off', 'sound': true}),
      AlertTiming.off,
    );
  });

  test('old vibrate switch migrates to one choice', () async {
    Future<AlertTiming> timing(Map<String, Object> v) async {
      SharedPreferences.setMockInitialValues(v);
      return AppSettings(await SharedPreferences.getInstance()).vibrateTiming;
    }

    expect(await timing({}), AlertTiming.end);
    expect(await timing({'vibrate': false}), AlertTiming.off);
    expect(await timing({'soundAtStart': true}), AlertTiming.start);
  });

  testWidgets('settings opens and changes appearance', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Black'));
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.colorScheme.surface, Colors.black);
  });
}

/// A stopwatch the test moves by hand.
class _FakeStopwatch implements Stopwatch {
  int ms = 0;

  @override
  int get elapsedMilliseconds => ms;

  @override
  void start() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAppIcons implements AppIconService {
  AppIconChoice icon = AppIconChoice.neon;

  @override
  Future<AppIconChoice> current() async => icon;

  @override
  Future<void> set(AppIconChoice icon) async => this.icon = icon;
}
