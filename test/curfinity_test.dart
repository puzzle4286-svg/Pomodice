import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/ui/curfinity.dart';
import 'package:pomodice/ui/steps_editor.dart';

void main() {
  test('endless uses Curfinity, as an icon and in text', () {
    expect(roundsIcon(0), curfinityIcon);
    final span = curfinitySpan('Loop 4/∞ · ∞');
    final parts = [
      for (final c in span.children!.cast<TextSpan>())
        (c.text, c.style?.fontFamily, c.semanticsLabel),
    ];
    // The icon's code point, which release builds keep in the font; ∞
    // itself is stripped on Android.
    const e = '\uE000';
    expect(parts, [
      ('Loop 4/', null, null),
      (e, 'Curfinity', '∞'),
      (' · ', null, null),
      (e, 'Curfinity', '∞'),
    ]);
    expect(span.toPlainText(), 'Loop 4/∞ · ∞');
    expect(File('assets/fonts/Curfinity.ttf').existsSync(), isTrue);
  });
}
