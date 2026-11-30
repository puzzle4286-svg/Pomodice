import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:randoro/app/app.dart';
import 'package:randoro/app/settings.dart';
import 'package:randoro/data/preset_store.dart';
import 'package:randoro/models/preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpApp(WidgetTester tester, Size size) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RandoroApp(settings: AppSettings(prefs), store: PresetStore(prefs)),
  );
  await tester.pumpAndSettle();
}

void main() {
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
      expect(find.text('Randoro'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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

  test('old sound settings migrate to one choice', () async {
    Future<SoundTiming> timing(Map<String, Object> v) async {
      SharedPreferences.setMockInitialValues(v);
      return AppSettings(await SharedPreferences.getInstance()).soundTiming;
    }

    expect(await timing({}), SoundTiming.end);
    expect(await timing({'sound': false}), SoundTiming.off);
    expect(await timing({'soundAtStart': true}), SoundTiming.start);
    expect(
      await timing({'soundTiming': 'off', 'sound': true}),
      SoundTiming.off,
    );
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
