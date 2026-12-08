import 'package:flutter/widgets.dart';

/// Curfinity: Pomodice's own endless symbol, used wherever something
/// is endless. Traced from a drawing into assets/curfinity.svg and
/// the Curfinity font.
const curfinityIcon = IconData(0xE000, fontFamily: 'Curfinity');

/// [text] with each ∞ drawn as Curfinity, for Text.rich.
///
/// Drawn with the icon's code point, not ∞ itself: release builds shrink
/// fonts to the code points icons use, and Android's then has no ∞, so
/// phones fell back to a plain one.
TextSpan curfinitySpan(String text, {TextStyle? style}) {
  final parts = text.split('∞');
  return TextSpan(
    style: style,
    children: [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0)
          TextSpan(
            text: String.fromCharCode(curfinityIcon.codePoint),
            semanticsLabel: '∞',
            style: const TextStyle(fontFamily: 'Curfinity'),
          ),
        if (parts[i].isNotEmpty) TextSpan(text: parts[i]),
      ],
    ],
  );
}
