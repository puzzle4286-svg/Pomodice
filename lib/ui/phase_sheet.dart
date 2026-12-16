// Page to create or edit one phase. Keeps a draft per type, so
// switching between Fixed, Random and Multiply loses nothing.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/preset.dart';
import '../util/format.dart';
import '../app/app.dart';
import '../app/settings.dart';
import 'blocked_apps_screen.dart';
import 'dice_editor.dart';
import 'expandable_wrap.dart';
import 'layout.dart';
import '../platform/macros.dart' show macroKindRuns;
import 'macros_section.dart';
import 'sound_picker_screen.dart';
import 'home_screen.dart' show contentMaxWidth, phaseIcon;

/// What the page returns: a phase to save, or a request to delete.
typedef PhaseSheetResult = ({Phase? phase, bool delete});

Future<PhaseSheetResult?> showPhaseEditor(
  BuildContext context, {
  Phase? initial,
  required Color color,
  required bool hasPrevious,
  List<InheritedBlock> inheritedBlocks = const [],
}) => Navigator.of(context).push<PhaseSheetResult>(
  MaterialPageRoute(
    builder: (_) => _PhaseSheet(
      initial: initial,
      color: color,
      hasPrevious: hasPrevious,
      inheritedBlocks: inheritedBlocks,
    ),
  ),
);

class _PhaseSheet extends StatefulWidget {
  const _PhaseSheet({
    this.initial,
    required this.color,
    required this.hasPrevious,
    this.inheritedBlocks = const [],
  });

  final Phase? initial;
  final Color color;
  final bool hasPrevious;

  /// Apps the groups around this phase block.
  final List<InheritedBlock> inheritedBlocks;

  @override
  State<_PhaseSheet> createState() => _PhaseSheetState();
}

class _PhaseSheetState extends State<_PhaseSheet> {
  late PhaseKind _kind = widget.initial?.kind ?? PhaseKind.fixed;
  late final _label = TextEditingController(text: widget.initial?.label ?? '');

  /// Null = the global sound from Settings.
  late String? _sound = widget.initial?.sound;

  /// Null = the global vibration from Settings.
  late String? _vibration = widget.initial?.vibration;

  /// Macro ids fired at the start and at the end.
  late List<String> _startMacros = [...?widget.initial?.startMacros];
  late List<String> _endMacros = [...?widget.initial?.endMacros];

  /// Apps blocked while it runs (every device's).
  late List<BlockedApp> _blockedApps = [...?widget.initial?.blockedApps];

  // Fixed draft.
  late final int _fixedStart = switch (widget.initial) {
    FixedPhase(:final seconds) => seconds,
    _ => 300,
  };
  late final _h = TextEditingController(text: _part(_fixedStart ~/ 3600));
  late final _m = TextEditingController(
    text: _part((_fixedStart % 3600) ~/ 60),
  );
  late final _s = TextEditingController(text: _part(_fixedStart % 60));

  // Random draft.
  late DiceExpr _randomDice = switch (widget.initial) {
    RandomPhase(:final dice) => dice,
    _ => const DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 20)]),
  };
  late TimeUnit _unit = switch (widget.initial) {
    RandomPhase(:final unit) => unit,
    _ => TimeUnit.minutes,
  };

  // Multiply draft.
  late bool _mulRandom = switch (widget.initial) {
    MultiplyPhase(:final random) => random,
    _ => true,
  };
  late final _factor = TextEditingController(
    text: switch (widget.initial) {
      MultiplyPhase(:final factor) => formatFactor(factor),
      _ => '2',
    },
  );
  late DiceExpr _mulDice = switch (widget.initial) {
    MultiplyPhase(:final dice) => dice,
    _ => const DiceExpr(terms: [DiceTerm(count: 1, min: 1, max: 12)]),
  };

  static String _part(int v) => v == 0 ? '' : '$v';

  @override
  void dispose() {
    for (final c in [_label, _h, _m, _s, _factor]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _fixedSeconds {
    int p(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
    return p(_h) * 3600 + p(_m) * 60 + p(_s);
  }

  double? get _factorValue {
    final v = double.tryParse(_factor.text.trim().replaceAll(',', '.'));
    return v == null || v < 0 ? null : v;
  }

  /// The phase as it stands, or null with a reason when it can't be saved.
  (Phase?, String?) _build() {
    final label = _label.text.trim();
    switch (_kind) {
      case PhaseKind.fixed:
        final s = _fixedSeconds;
        if (s <= 0) return (null, 'Set a duration longer than 0.');
        return (
          FixedPhase(
            label: label,
            sound: _sound,
            vibration: _vibration,
            startMacros: _startMacros,
            endMacros: _endMacros,
            blockedApps: _blockedApps,
            seconds: s,
          ),
          null,
        );
      case PhaseKind.random:
        if (!_randomDice.isValid) {
          return (null, 'Check the dice: “from” must not be above “to”.');
        }
        return (
          RandomPhase(
            label: label,
            sound: _sound,
            vibration: _vibration,
            startMacros: _startMacros,
            endMacros: _endMacros,
            blockedApps: _blockedApps,
            dice: _randomDice,
            unit: _unit,
          ),
          null,
        );
      case PhaseKind.multiply:
        if (_mulRandom) {
          if (!_mulDice.isValid) {
            return (null, 'Check the dice: “from” must not be above “to”.');
          }
          return (
            MultiplyPhase(
              label: label,
              sound: _sound,
              vibration: _vibration,
              startMacros: _startMacros,
              endMacros: _endMacros,
              blockedApps: _blockedApps,
              random: true,
              dice: _mulDice,
              factor: _factorValue ?? 2,
            ),
            null,
          );
        }
        final f = _factorValue;
        if (f == null) return (null, 'Enter a number to multiply by.');
        return (
          MultiplyPhase(
            label: label,
            sound: _sound,
            vibration: _vibration,
            startMacros: _startMacros,
            endMacros: _endMacros,
            blockedApps: _blockedApps,
            random: false,
            factor: f,
            dice: _mulDice,
          ),
          null,
        );
    }
  }

  void _save() {
    final (phase, error) = _build();
    if (phase == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error!)));
      return;
    }
    Navigator.pop(context, (phase: phase, delete: false));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final editing = widget.initial != null;

    final general = <Widget>[
      SegmentedButton<PhaseKind>(
        showSelectedIcon: false,
        segments: [
          for (final k in PhaseKind.values)
            ButtonSegment(
              value: k,
              icon: Icon(phaseIcon(k)),
              label: Text(phaseKindLabel(k)),
            ),
        ],
        selected: {_kind},
        onSelectionChanged: (s) {
          HapticFeedback.selectionClick();
          setState(() => _kind = s.first);
        },
      ),
      const SizedBox(height: 8),
      Text(
        switch (_kind) {
          PhaseKind.fixed => 'Always the same length.',
          PhaseKind.random =>
            'A new length is rolled each time this phase starts.',
          PhaseKind.multiply =>
            'Takes the length of the phase before and multiplies it.',
        },
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      if (_kind == PhaseKind.multiply && !widget.hasPrevious) ...[
        const SizedBox(height: 4),
        Text(
          'There is no phase before this one in the first round, so it will last 1 second there.',
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
        ),
      ],
      const SizedBox(height: 16),
      TextField(
        controller: _label,
        maxLength: 30,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Name (optional)',
          hintText: 'e.g. Focus',
          border: OutlineInputBorder(),
        ),
      ),
    ];
    final kindEditor = AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: switch (_kind) {
        PhaseKind.fixed => _fixedEditor(theme),
        PhaseKind.random => _randomEditor(theme),
        PhaseKind.multiply => _multiplyEditor(theme),
      },
    );
    final alerts = <Widget>[
      const SizedBox(height: 24),
      _soundTile(theme),
      _vibrationTile(),
      _macroTile(atEnd: false),
      _macroTile(atEnd: true),
      BlockedAppsTile(
        selected: _blockedApps,
        inherited: widget.inheritedBlocks,
        onChanged: (v) => setState(() => _blockedApps = v),
      ),
      if (editing) ...[
        const SizedBox(height: 24),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete phase'),
          onPressed: () => Navigator.pop(context, (phase: null, delete: true)),
        ),
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit phase' : 'Add phase'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: SafeArea(
        // Top-aligned: short types (Fixed) must not float to the middle.
        child: isWide(context)
            ? WideColumns(
                left: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 0, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...general, ...alerts],
                  ),
                ),
                right: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(0, 8, 16, 32),
                  child: kindEditor,
                ),
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...general,
                        const SizedBox(height: 8),
                        kindEditor,
                        ...alerts,
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// The phase's sound: Default (follows Settings) or one picked by name.
  Widget _soundTile(ThemeData theme) {
    final settings = AppScope.of(context).settings;
    final global = settings.alertSound;
    // A deleted custom sound shows (and saves) as Default.
    final own = settings.soundById(_sound);
    final title = settings.soundAtStart
        ? 'Sound at the start'
        : 'Sound at the end';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.music_note_outlined),
      title: Text(title),
      subtitle: Text(
        own == null ? 'Default (${settings.soundFor(null).label})' : own.label,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final r = await pickSound(
          context,
          selected: own?.id,
          defaultSound: global,
          title: title,
        );
        if (r != null) setState(() => _sound = r.value);
      },
    );
  }

  /// The phase's vibration: Default (follows Settings) or one by name.
  Widget _vibrationTile() {
    final settings = AppScope.of(context).settings;
    final global = settings.alertVibration;
    // A deleted recorded vibration shows (and saves) as Default.
    final own = settings.vibrationById(_vibration);
    final title = settings.vibrateTiming == AlertTiming.start
        ? 'Vibration at the start'
        : 'Vibration at the end';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.vibration),
      title: Text(title),
      subtitle: Text(
        (own == null
                ? 'Default (${settings.vibrationFor(null).label})'
                : own.label) +
            (isMobilePlatform ? '' : '\nNo effect on desktop'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final r = await pickVibration(
          context,
          selected: own?.id,
          defaultVibration: global,
          title: title,
        );
        if (r != null) setState(() => _vibration = r.value);
      },
    );
  }

  /// The macros fired when the phase starts, or when it ends.
  Widget _macroTile({required bool atEnd}) {
    final settings = AppScope.of(context).settings;
    // Deleted macros show (and save) as gone.
    final ids = [
      for (final id in atEnd ? _endMacros : _startMacros)
        if (settings.macroById(id) != null) id,
    ];
    // Only this device's kinds are named; the others are kept for theirs.
    final names = [
      for (final id in ids)
        if (settings.macroById(id)! case final m when macroKindRuns(m.kind))
          m.displayName,
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(atEnd ? Icons.logout : Icons.bolt_outlined),
      title: Text(atEnd ? 'Macros at the end' : 'Macros at the start'),
      subtitle: Text(names.isEmpty ? 'None' : names.join(', ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final r = await pickMacros(context, selected: ids, atEnd: atEnd);
        if (r == null) return;
        setState(() => atEnd ? _endMacros = r : _startMacros = r);
      },
    );
  }

  Widget _fixedEditor(ThemeData theme) {
    Widget field(TextEditingController c, String label) => Expanded(
      child: TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        textAlign: TextAlign.center,
        decoration: InputDecoration(
          labelText: label,
          hintText: '0',
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
    void set(int seconds) {
      HapticFeedback.selectionClick();
      setState(() {
        _h.text = _part(seconds ~/ 3600);
        _m.text = _part((seconds % 3600) ~/ 60);
        _s.text = _part(seconds % 60);
      });
    }

    const quick = [3600, 1800, 1500, 900, 600, 300, 60];
    return Column(
      key: const ValueKey('fixed'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Duration', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Row(
          children: [
            field(_h, 'Hours'),
            const SizedBox(width: 8),
            field(_m, 'Minutes'),
            const SizedBox(width: 8),
            field(_s, 'Seconds'),
          ],
        ),
        const SizedBox(height: 8),
        ExpandableWrap(
          label: 'Presets',
          itemExtent: _DurationPill.width,
          selectedIndex: quick.indexOf(_fixedSeconds),
          children: [
            for (final q in quick)
              _DurationPill(
                label: formatTotal(q),
                selected: _fixedSeconds == q,
                onPressed: () => set(q),
              ),
          ],
        ),
      ],
    );
  }

  Widget _randomEditor(ThemeData theme) => Column(
    key: const ValueKey('random'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Each point of the roll is one…', style: theme.textTheme.labelLarge),
      const SizedBox(height: 8),
      SegmentedButton<TimeUnit>(
        showSelectedIcon: false,
        segments: [
          for (final u in TimeUnit.values)
            ButtonSegment(
              value: u,
              label: Text(u.label.substring(0, u.label.length - 1)),
            ),
        ],
        selected: {_unit},
        onSelectionChanged: (s) {
          HapticFeedback.selectionClick();
          setState(() => _unit = s.first);
        },
      ),
      const SizedBox(height: 16),
      DiceExprEditor(
        initial: _randomDice,
        color: widget.color,
        unitLabel: _unit.label.toLowerCase(),
        formatValue: (v) => formatTotal(v * _unit.secs),
        onChanged: (e) => setState(() => _randomDice = e),
      ),
    ],
  );

  Widget _multiplyEditor(ThemeData theme) => Column(
    key: const ValueKey('multiply'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Multiply by', style: theme.textTheme.labelLarge),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: false,
            icon: Icon(Icons.timer_outlined),
            label: Text('Fixed'),
          ),
          ButtonSegment(
            value: true,
            icon: Icon(Icons.casino_outlined),
            label: Text('Random'),
          ),
        ],
        selected: {_mulRandom},
        onSelectionChanged: (s) {
          HapticFeedback.selectionClick();
          setState(() => _mulRandom = s.first);
        },
      ),
      const SizedBox(height: 16),
      if (_mulRandom)
        DiceExprEditor(
          initial: _mulDice,
          color: widget.color,
          unitLabel: '× previous',
          formatValue: (v) => '×$v',
          onChanged: (e) => setState(() => _mulDice = e),
        )
      else
        TextField(
          controller: _factor,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            LengthLimitingTextInputFormatter(8),
          ],
          decoration: InputDecoration(
            labelText: 'Multiplier',
            prefixText: '× ',
            hintText: 'e.g. 1.5',
            helperText:
                'Previous 10m × ${_factorValue == null ? '?' : formatFactor(_factorValue!)}'
                ' = ${_factorValue == null ? '?' : formatTotal((600 * _factorValue!).round())}',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
    ],
  );
}

/// A quick duration option: same chip shape as the dice adders, filled
/// when it matches the entered duration.
class _DurationPill extends StatelessWidget {
  const _DurationPill({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  static const double width = 72;

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? scheme.secondaryContainer : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: width,
            height: 32,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
