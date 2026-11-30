// Builds a dice expression like "2d20 + 1d5 + 3".
//
// Quick buttons (Custom, d20 … d4) add a die; tapping the same one again
// adds another of it (d20 → 2d20). Each row can be tuned by hand: how
// many, and the lowest/highest face (so "5–20" works too). A live chart
// shows how likely each total is, so the bell curve of several dice is
// visible as you build it.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/dice.dart';
import '../models/preset.dart';
import 'expandable_wrap.dart';

class DiceExprEditor extends StatefulWidget {
  const DiceExprEditor({
    super.key,
    required this.initial,
    required this.onChanged,
    required this.color,
    this.formatValue,
    this.unitLabel = '',
  });

  final DiceExpr initial;
  final ValueChanged<DiceExpr> onChanged;
  final Color color;

  /// Turns a rolled total into display text (e.g. "20m"); default plain.
  final String Function(int value)? formatValue;

  /// Shown after the notation, e.g. "minutes".
  final String unitLabel;

  @override
  State<DiceExprEditor> createState() => _DiceExprEditorState();
}

class _Row {
  _Row(DiceTerm t)
    : count = t.count,
      min = TextEditingController(text: '${t.min}'),
      max = TextEditingController(text: '${t.max}');

  int count;
  final TextEditingController min;
  final TextEditingController max;

  int? get minValue => int.tryParse(min.text.trim());
  int? get maxValue => int.tryParse(max.text.trim());
  bool get valid =>
      minValue != null &&
      maxValue != null &&
      minValue! >= 0 &&
      minValue! <= maxValue!;

  DiceTerm? get term =>
      valid ? DiceTerm(count: count, min: minValue!, max: maxValue!) : null;

  void dispose() {
    min.dispose();
    max.dispose();
  }
}

class _DiceExprEditorState extends State<DiceExprEditor> {
  late final List<_Row> _rows = [for (final t in widget.initial.terms) _Row(t)];
  // No control for it any more; kept so older presets keep their value.
  late final int _bonus = widget.initial.bonus;

  static const _quickDice = [20, 12, 10, 8, 6, 4];

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  DiceExpr? get _expr {
    final terms = [for (final r in _rows) r.term];
    if (terms.isEmpty || terms.any((t) => t == null)) return null;
    return DiceExpr(terms: terms.cast<DiceTerm>(), bonus: _bonus);
  }

  void _changed() {
    setState(() {});
    final e = _expr;
    if (e != null) widget.onChanged(e);
  }

  void _addDie(int sides) {
    HapticFeedback.selectionClick();
    final existing = _rows.where((r) => r.minValue == 1 && r.maxValue == sides);
    if (existing.isNotEmpty) {
      existing.first.count = (existing.first.count + 1).clamp(1, 99);
    } else {
      _rows.add(_Row(DiceTerm(count: 1, min: 1, max: sides)));
    }
    _changed();
  }

  void _removeRow(int i) {
    _rows.removeAt(i).dispose();
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final expr = _expr;
    final fmt = widget.formatValue ?? (v) => '$v';
    // Every adder is as wide as "Custom" needs at the current text size,
    // so the label never gets squeezed and the rows still line up.
    final dieWidth = _DieButton.widthFor(context, 'Custom');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpandableWrap(
          label: 'Add dice',
          itemExtent: dieWidth,
          children: [
            _DieButton(
              width: dieWidth,
              label: 'Custom',
              tooltip: 'Add a custom range, e.g. 5–20',
              onPressed: () {
                HapticFeedback.selectionClick();
                _rows.add(_Row(const DiceTerm(count: 1, min: 1, max: 10)));
                _changed();
              },
            ),
            for (final s in _quickDice)
              _DieButton(
                width: dieWidth,
                label: 'd$s',
                tooltip: 'Add a $s-sided die',
                onPressed: () => _addDie(s),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Add at least one die or range.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        for (var i = 0; i < _rows.length; i++) ...[
          _TermRow(
            row: _rows[i],
            onChanged: _changed,
            onRemove: () => _removeRow(i),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        if (expr != null)
          _Preview(
            expr: expr,
            color: widget.color,
            format: fmt,
            unitLabel: widget.unitLabel,
          ),
      ],
    );
  }
}

class _TermRow extends StatelessWidget {
  const _TermRow({
    required this.row,
    required this.onChanged,
    required this.onRemove,
  });

  final _Row row;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final invalid = !row.valid;
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      isDense: true,
      border: const OutlineInputBorder(),
      errorText: invalid ? '' : null,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
    final numbers = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(5),
    ];
    final stepper = _Stepper(
      value: row.count,
      min: 1,
      max: 99,
      label: '${row.count}',
      semantics: 'How many',
      onChanged: (v) {
        row.count = v;
        onChanged();
      },
    );
    final times = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text('×', style: theme.textTheme.titleMedium),
    );
    final range = [
      Expanded(
        child: TextField(
          controller: row.min,
          decoration: deco('From'),
          keyboardType: TextInputType.number,
          inputFormatters: numbers,
          textAlign: TextAlign.center,
          onChanged: (_) => onChanged(),
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6),
        child: Text('–'),
      ),
      Expanded(
        child: TextField(
          controller: row.max,
          decoration: deco('To'),
          keyboardType: TextInputType.number,
          inputFormatters: numbers,
          textAlign: TextAlign.center,
          onChanged: (_) => onChanged(),
        ),
      ),
    ];
    final remove = IconButton(
      tooltip: 'Remove',
      visualDensity: VisualDensity.compact,
      icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
      onPressed: onRemove,
    );
    // Narrow: count and remove on one line, the range under it.
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 300
          ? Column(
              children: [
                Row(children: [stepper, times, const Spacer(), remove]),
                const SizedBox(height: 8),
                Row(children: range),
              ],
            )
          : Row(children: [stepper, times, ...range, remove]),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.semantics,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final String label;
  final String semantics;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Fewer',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove, size: 18),
            onPressed: value > min ? () => onChanged(value - 1) : null,
          ),
          Semantics(
            label: '$semantics $label',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 24),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'More',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 18),
            onPressed: value < max ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }
}

/// Notation, range, average and a chart of how likely each total is.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.expr,
    required this.color,
    required this.format,
    required this.unitLabel,
  });

  final DiceExpr expr;
  final Color color;
  final String Function(int) format;
  final String unitLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dist = Distribution.of(expr);
    final tab = const [FontFeature.tabularFigures()];
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: tab,
    );
    final flat =
        expr.terms.every((t) => t.count == 1) && expr.terms.length == 1;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            unitLabel.isEmpty ? expr.notation : '${expr.notation}  $unitLabel',
            style: theme.textTheme.titleMedium?.copyWith(fontFeatures: tab),
          ),
          const SizedBox(height: 4),
          Text(
            [
              format(expr.low) == format(expr.high)
                  ? 'Always ${format(expr.low)}'
                  : '${format(expr.low)} – ${format(expr.high)}',
              'average ${format(expr.mean.round())}',
              flat ? 'every value equally likely' : 'middle values more likely',
            ].join(' · '),
            style: muted,
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Chart of how likely each total is',
            excludeSemantics: true,
            child: SizedBox(
              height: 64,
              child: CustomPaint(
                painter: _BarsPainter(
                  dist.bars,
                  color,
                  scheme.surfaceContainerHighest,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(format(dist.low), style: muted),
              const Spacer(),
              Text(format(dist.high), style: muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.bars, this.color, this.track);

  final List<double> bars;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final gap = bars.length > 24 ? 1.0 : 3.0;
    final w = (size.width - gap * (bars.length - 1)) / bars.length;
    final paint = Paint()..color = color;
    // Baseline track, then the bars.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, size.width, 1),
      Paint()..color = track,
    );
    for (var i = 0; i < bars.length; i++) {
      final x = i * (w + gap);
      final h = (bars[i] * size.height).clamp(2.0, size.height);
      final r = Radius.circular(w < 6 ? 1 : 3);
      canvas.drawRRect(
        RRect.fromLTRBR(x, size.height - h, x + w, size.height, r),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.bars != bars || old.color != color || old.track != track;
}

/// One "add" option in the dice chooser: a chip-style button with a
/// "+" in the accent colour, all the same width so rows line up.
class _DieButton extends StatelessWidget {
  const _DieButton({
    required this.width,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  /// Width that fits [label] with the "+" icon and comfortable padding.
  static double widthFor(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    // icon 18 + gap 4 + 12 padding each side
    return (painter.width + 18 + 4 + 24).ceilToDouble();
  }

  final double width;

  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: width,
              height: 32,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 18, color: scheme.primary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: theme.textTheme.labelLarge),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
