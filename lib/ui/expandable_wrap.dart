// A labelled set of choices that shows only its first row until the label
// is tapped; tapping again closes it. Closed by default. When the selected
// choice is not in the first row, it takes that row's last place, so the
// current choice is always visible. Same as Lifestring's activity editor.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class ExpandableWrap extends StatefulWidget {
  const ExpandableWrap({
    super.key,
    required this.label,
    required this.itemExtent,
    required this.children,
    this.selectedIndex = -1,
    this.labelStyle,
  });

  static const double spacing = 8;

  final String label;

  /// Defaults to labelLarge.
  final TextStyle? labelStyle;

  /// Width of every child.
  final double itemExtent;

  /// Index of the selected child, or -1 for none.
  final int selectedIndex;
  final List<Widget> children;

  @override
  State<ExpandableWrap> createState() => _ExpandableWrapState();
}

class _ExpandableWrapState extends State<ExpandableWrap> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: Key('${widget.label.toLowerCase()}-section-toggle'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      overflow: TextOverflow.ellipsis,
                      style: widget.labelStyle ?? theme.textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Points right when closed, down when open.
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = ExpandableWrap.spacing;
            final perRow = math.max(
              1,
              ((constraints.maxWidth + spacing) / (widget.itemExtent + spacing))
                  .floor(),
            );
            final all = widget.children;
            final List<Widget> shown;
            if (_open || all.length <= perRow) {
              shown = all;
            } else if (widget.selectedIndex >= perRow) {
              shown = [...all.take(perRow - 1), all[widget.selectedIndex]];
            } else {
              shown = all.take(perRow).toList();
            }
            return AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: shown,
              ),
            );
          },
        ),
      ],
    );
  }
}
