import 'package:flutter/widgets.dart';

/// Curfinity: Pomodice's own endless symbol, used wherever something
/// is endless. Traced from a drawing into assets/curfinity.svg and
/// the Curfinity font.
const curfinityIcon = IconData(0xE000, fontFamily: 'Curfinity');

/// [text] with each ∞ drawn as Curfinity, for Text.rich.
TextSpan curfinitySpan(String text, {TextStyle? style}) {
  final parts = text.split('∞');
  return TextSpan(
    style: style,
    children: [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0)
          const TextSpan(
            text: '∞',
            style: TextStyle(fontFamily: 'Curfinity'),
          ),
        if (parts[i].isNotEmpty) TextSpan(text: parts[i]),
      ],
    ],
  );
}
