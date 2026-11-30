import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show pumpApp;

/// Scrolls the visible screen (down, then back up) until [text] shows.
Future<void> reveal(WidgetTester tester, String text) async {
  final target = find.text(text);
  for (final dy in [-40.0, 40.0]) {
    for (var i = 0; i < 60 && target.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scaffold).last, Offset(0, dy));
      await tester.pumpAndSettle();
    }
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

/// Every screen at small and odd desktop window sizes: nothing overflows.
void main() {
  const sizes = [
    Size(200, 200),
    Size(260, 260),
    Size(320, 480),
    Size(480, 260),
    Size(1000, 330),
    Size(200, 700),
    Size(700, 500),
  ];
  for (final size in sizes) {
    testWidgets('all screens fit at $size', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await pumpApp(tester, size);

      // Settings, scrolled through.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(Scrollable).last,
        const Offset(0, -3000),
        3000,
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Timer editor and a phase.
      await reveal(tester, 'Dice drill');
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Dice drill'));
      await tester.pumpAndSettle();
      await reveal(tester, 'Warm up');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warm up'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(Scrollable).last,
        const Offset(0, -3000),
        3000,
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // A running timer.
      await reveal(tester, 'Random focus');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Random focus'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
