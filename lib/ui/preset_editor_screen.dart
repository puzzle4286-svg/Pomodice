// Full-page editor for a timer: name, colour, rounds, and its phases and
// groups (tap or long-press to edit, swipe right to duplicate, left to
// delete). Returns the saved preset, or null.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'layout.dart';
import 'home_screen.dart' show contentMaxWidth;
import 'expandable_wrap.dart';
import 'steps_editor.dart';
import 'swipe_actions.dart';

/// Colours a timer can have: the same pool as the theme accent picker.
final List<int> timerColors = [for (final a in AccentPalette.values) a.seed];

class PresetEditorScreen extends StatefulWidget {
  const PresetEditorScreen({super.key, this.initial});

  final Preset? initial;

  @override
  State<PresetEditorScreen> createState() => _PresetEditorScreenState();
}

class _PresetEditorScreenState extends State<PresetEditorScreen>
    with StepListEditing {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late int _color = widget.initial?.color ?? _nextColor();

  /// Rounds; 0 is endless (the default for a new timer).
  late int _rounds = widget.initial?.repeat ?? 0;
  late final List<TimerStep> _steps = [...?widget.initial?.steps];
  bool _dirty = false;

  @override
  List<TimerStep> get steps => _steps;
  @override
  Color get stepColor => Color(_color);
  @override
  bool get startsTimer => true;
  @override
  bool get keepsOnePhase => true;
  @override
  String get orphanNote =>
      'needs a phase before it${_rounds != 1 ? ' (1s in round 1)' : ''}';
  @override
  Map<TimerStep, Range> get stepRanges => presetRanges(_draft()).steps;

  Preset _draft() => Preset(
    id: widget.initial?.id ?? '',
    name: _name.text.trim(),
    color: _color,
    repeat: _rounds,
    steps: List.of(_steps),
  );

  int _nextColor() {
    final used = {for (final p in AppScope.of(context).store.presets) p.color};
    return timerColors.firstWhere(
      (c) => !used.contains(c),
      orElse: () => timerColors.first,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  void touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
  });

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Give the timer a name.')));
      return;
    }
    if (flattenPhases(_steps).isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Add at least one phase.')),
        );
      return;
    }
    final p = _draft();
    Navigator.pop(
      context,
      p.copyWith(id: p.id.isEmpty ? Preset.newId() : null),
    );
  }

  Future<void> _delete() async {
    final p = widget.initial!;
    final store = AppScope.of(context).store;
    final nav = Navigator.of(context);
    final ok = await confirmDeleteDialog(
      context,
      title: 'Delete ${p.name}?',
      message: 'The timer and all its phases will be removed.',
    );
    if (!ok) return;
    await store.delete(p.id);
    nav.pop(); // no result: nothing to save
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ranges = presetRanges(_draft());

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          autofocus: widget.initial == null,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Random focus',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _dirty = true,
        ),
        const SizedBox(height: 8),
        ExpandableWrap(
          label: 'Colour',
          itemExtent: 40,
          selectedIndex: timerColors.indexOf(_color),
          children: [
            for (final c in timerColors)
              _Swatch(
                color: c,
                selected: c == _color,
                onTap: () => touch(() => _color = c),
              ),
          ],
        ),
        const SizedBox(height: 8),
        roundsRow(
          context,
          value: _rounds,
          min: 0,
          subtitle: roundsText(_rounds),
          onChanged: (v) => touch(() => _rounds = v),
        ),
        endlessHint(context, endlessOthers),
      ],
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Phases',
          style: theme.textTheme.titleMedium?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _steps.isEmpty
              ? 'Add a phase to get started.'
              : [
                  if (_rounds > 1 && !ranges.endless) 'All rounds:',
                  formatRunRange(
                    ranges.low,
                    ranges.high,
                    endless: ranges.endless,
                  ),
                ].join(' '),
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
    // Last on the page, as in the house style; only for saved timers.
    final delete = widget.initial == null
        ? null
        // Full width with the label centred, like Delete phase.
        : Padding(
            padding: const EdgeInsets.only(top: 24),
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete timer'),
            ),
          );
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await confirmDiscardDialog(context, 'timer')) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.initial == null ? 'New timer' : 'Edit timer'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(onPressed: _save, child: const Text('Save')),
            ),
          ],
        ),
        floatingActionButton: addButtons(),
        body: SafeArea(
          child: isWide(context)
              ? WideColumns(
                  left: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 0, 32),
                    children: [details, ?delete],
                  ),
                  right: stepList(
                    const EdgeInsets.fromLTRB(0, 8, 16, 96),
                    heading,
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: contentMaxWidth,
                    ),
                    child: stepList(
                      const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          details,
                          const SizedBox(height: 16),
                          heading,
                        ],
                      ),
                      footer: delete,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Color(color);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Colour',
      excludeSemantics: true,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          if (!selected) HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: selected
                ? Border.all(
                    color: Theme.of(context).colorScheme.onSurface,
                    width: 3,
                  )
                : null,
          ),
          child: selected
              ? Icon(Icons.check, color: onColor(c), size: 20)
              : null,
        ),
      ),
    );
  }
}
