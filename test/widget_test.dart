import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:randoro/app/app.dart';
import 'package:randoro/app/settings.dart';
import 'package:randoro/data/preset_store.dart';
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
      await tester.ensureVisible(find.text('d20'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('d20'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3d20 + 1d5'), findsWidgets);
      await tester.ensureVisible(find.text('Multiply'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Multiply'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // dismiss = cancel
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Edit timer'), findsNothing);
      // Start a timer.
      await tester.tap(find.byTooltip('Start Random focus'));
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
