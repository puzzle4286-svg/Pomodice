// Breakpoints for desktop and tablet layouts. Phones keep one column;
// from [wideWidth] up, screens split into columns or a grid.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// From this width, two columns / a card grid.
const double wideWidth = 900;

/// Widest the whole content gets on very large screens.
const double wideMaxWidth = 1600;

/// Narrowest a timer card gets in the home grid.
const double cardMinWidth = 300;

/// Desktop window too small for the timer's normal layout (ring plus
/// controls, side by side in landscape): it then shows only the ring.
bool isTinyWindow(BuildContext context) {
  if (isMobilePlatform) return false;
  final s = MediaQuery.sizeOf(context);
  return s.width > s.height
      ? s.width < 480 || s.height < 260
      : s.width < 300 || s.height < 420;
}

/// Narrow window (small desktop window or phone in split screen):
/// tighter margins and a smaller add button.
bool isNarrow(BuildContext context) => MediaQuery.sizeOf(context).width < 360;

bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideWidth;

/// Phones and tablets can vibrate and have app permissions; desktops can't.
bool get isMobilePlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Columns side by side (50/50 unless [leftWidth] is set), top-aligned,
/// each scrolling on its own.
class WideColumns extends StatelessWidget {
  const WideColumns({
    super.key,
    required this.left,
    required this.right,
    this.leftWidth,
  });

  /// Null splits the width 50/50.

  final Widget left;
  final Widget right;
  final double? leftWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: wideMaxWidth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leftWidth case final w?)
              SizedBox(width: w, child: left)
            else
              Expanded(child: left),
            const SizedBox(width: 24),
            Expanded(child: right),
          ],
        ),
      ),
    );
  }
}
