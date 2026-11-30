// Full-page editor for a timer: name, colour, loop, and its phases
// (tap or long-press to edit, swipe right to duplicate, left to delete).
// Returns the saved preset, or null.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'layout.dart';
import 'home_screen.dart' show contentMaxWidth, phaseIcon;
import 'expandable_wrap.dart';
import 'phase_sheet.dart';
import 'swipe_actions.dart';

/// Colours a timer can have: the same pool as the theme accent picker.
final List<int> timerColors = [for (final a in AccentPalette.values) a.seed];

class PresetEditorScreen extends StatefulWidget {
  const PresetEditorScreen({super.key, this.initial});

  final Preset? initial;

  @override
  State<PresetEditorScreen> createState() => _PresetEditorScreenState();
}

class _PresetEditorScreenState extends State<PresetEditorScreen> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late int _color = widget.initial?.color ?? _nextColor();
  late bool _loop = widget.initial?.loop ?? true;
  late final List<Phase> _phases = [...?widget.initial?.phases];
  bool _dirty = false;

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

  void _touch(VoidCallback f) => setState(() {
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
    if (_phases.isEmpty) {
      _needsPhase('Add at least one phase.');
      return;
    }
    Navigator.pop(
      context,
      Preset(
        id: widget.initial?.id ?? Preset.newId(),
        name: name,
        color: _color,
        loop: _loop,
        phases: List.of(_phases),
      ),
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

  /// A timer always keeps at least one phase.
  void _needsPhase(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static const _lastPhase =
      'A timer needs at least one phase. Add another before deleting this one.';

  Future<void> _editPhase(int? index) async {
    final r = await showPhaseEditor(
      context,
      initial: index == null ? null : _phases[index],
      color: Color(_color),
      hasPrevious: (index ?? _phases.length) > 0,
    );
    if (r == null) return;
    if (r.delete && _phases.length == 1) return _needsPhase(_lastPhase);
    _touch(() {
      if (r.delete && index != null) {
        _phases.removeAt(index);
      } else if (r.phase case final p?) {
        if (index == null) {
          _phases.add(p);
        } else {
          _phases[index] = p;
        }
      }
    });
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes to this timer will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ranges = presetRanges(
      Preset(id: '', name: '', loop: _loop, phases: _phases),
    );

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
                onTap: () => _touch(() => _color = c),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Loop'),
          subtitle: Text(
            _loop
                ? 'Starts again after the last phase'
                : 'Stops after the last phase',
          ),
          value: _loop,
          onChanged: (v) => _touch(() => _loop = v),
        ),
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
          _phases.isEmpty
              ? 'Add a phase to get started.'
              : formatRange(ranges.low, ranges.high),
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
    Widget phaseList(EdgeInsets padding, Widget header, {Widget? footer}) =>
        ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: padding,
          header: header,
          footer: footer,
          itemCount: _phases.length,
          onReorderItem: (a, b) => _touch(() {
            _phases.insert(b, _phases.removeAt(a));
          }),
          itemBuilder: _phaseRow,
        );

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmDiscard()) nav.pop();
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
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editPhase(null),
          icon: const Icon(Icons.add),
          label: const Text('Add phase'),
        ),
        body: SafeArea(
          child: isWide(context)
              ? WideColumns(
                  left: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 0, 32),
                    children: [details, ?delete],
                  ),
                  right: phaseList(
                    const EdgeInsets.fromLTRB(0, 8, 16, 96),
                    heading,
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: contentMaxWidth,
                    ),
                    child: phaseList(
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

  Widget _phaseRow(BuildContext context, int i) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = Color(_color);
    final ranges = presetRanges(
      Preset(id: '', name: '', loop: _loop, phases: _phases),
    );
    final p = _phases[i];
    final r = ranges.phases[i];
    final orphan = p is MultiplyPhase && i == 0;
    return SwipeActions(
      key: ObjectKey(p),
      onEdit: () => _editPhase(i),
      margin: const EdgeInsets.only(bottom: 6),
      radius: 4,
      onDuplicate: () =>
          _touch(() => _phases.insert(i + 1, Phase.fromJson(p.toJson()))),
      confirmDelete: () async {
        if (_phases.length == 1) {
          _needsPhase(_lastPhase);
          return false;
        }
        return confirmDeleteDialog(
          context,
          title: p.label.isEmpty ? 'Delete this phase?' : 'Delete ${p.label}?',
          message: 'The phase will be removed from this timer.',
        );
      },
      onDelete: () => _touch(() => _phases.removeAt(i)),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => _editPhase(i),
            onLongPress: () => _editPhase(i),
            child: EntryStrip(
              color: color,
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
              child: Row(
                children: [
                  Icon(phaseIcon(p.kind), size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.label.isEmpty
                              ? '${phaseKindLabel(p.kind)} phase'
                              : p.label,
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          orphan
                              ? '${phaseSummary(p)} · needs a phase before it${_loop ? ' (1s in round 1)' : ''}'
                              : '${phaseSummary(p)} · ${formatRange(r.low, r.high)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: orphan
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        Icons.drag_indicator,
                        color: scheme.onSurfaceVariant,
                      ),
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
