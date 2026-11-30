import 'package:flutter/material.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'preset_editor_screen.dart';
import 'settings_screen.dart';
import 'timer_screen.dart';

/// Widest the content column gets on desktop.
const double contentMaxWidth = 720;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final theme = Theme.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, null),
        icon: const Icon(Icons.add),
        label: const Text('New timer'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListenableBuilder(
              listenable: store,
              builder: (context, _) {
                final presets = store.presets;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Randoro',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w500,
                                        shadows: Neon.textGlow(
                                          context,
                                          theme.colorScheme.primary,
                                        ),
                                      ),
                                ),
                                Text(
                                  presets.length == 1
                                      ? '1 timer'
                                      : '${presets.length} timers',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Settings',
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SettingsScreen(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: presets.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  'No timers yet. Tap New timer to make one.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          : ReorderableListView.builder(
                              buildDefaultDragHandles: false,
                              padding: const EdgeInsets.only(bottom: 96),
                              itemCount: presets.length,
                              onReorderItem: store.reorder,
                              itemBuilder: (context, i) => PresetCard(
                                key: ValueKey(presets[i].id),
                                preset: presets[i],
                                index: i,
                                onStart: () => _start(context, presets[i]),
                                onEdit: () => _openEditor(context, presets[i]),
                                onDuplicate: () => store.duplicate(presets[i]),
                                onDelete: () => _delete(context, presets[i], i),
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _start(BuildContext context, Preset p) {
    if (p.phases.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${p.name} has no phases yet. Edit it to add some.'),
        ),
      );
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => TimerScreen(preset: p)));
  }

  Future<void> _openEditor(BuildContext context, Preset? p) async {
    final store = AppScope.of(context).store;
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<Preset>(
      MaterialPageRoute(builder: (_) => PresetEditorScreen(initial: p)),
    );
    if (result == null) return;
    try {
      await store.upsert(result);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not complete that: $e')),
      );
    }
  }

  Future<void> _delete(BuildContext context, Preset p, int index) async {
    final store = AppScope.of(context).store;
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Delete ${p.name}?'),
        content: const Text('The timer and all its phases will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await store.delete(p.id);
  }
}

enum _CardAction { edit, duplicate, delete }

class PresetCard extends StatelessWidget {
  const PresetCard({
    super.key,
    required this.preset,
    required this.index,
    required this.onStart,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
  });

  final Preset preset;
  final int index;
  final VoidCallback onStart;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = Color(preset.color);
    final ranges = presetRanges(preset);
    final phaseCount = preset.phases.length;
    final caption = [
      if (phaseCount == 0)
        'No phases'
      else
        phaseCount == 1 ? '1 phase' : '$phaseCount phases',
      if (phaseCount > 0)
        '${preset.loop ? 'Each round' : 'Total'} ${formatRange(ranges.low, ranges.high)}',
      preset.loop ? 'Loops' : 'Runs once',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onStart,
        onLongPress: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ActivityDot(color: color, size: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      preset.name,
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Start ${preset.name}',
                    icon: const Icon(Icons.play_arrow),
                    onPressed: onStart,
                  ),
                  PopupMenuButton<_CardAction>(
                    tooltip: 'More',
                    onSelected: (a) => switch (a) {
                      _CardAction.edit => onEdit(),
                      _CardAction.duplicate => onDuplicate(),
                      _CardAction.delete => onDelete(),
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: _CardAction.edit,
                        child: ListTile(
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: _CardAction.duplicate,
                        child: ListTile(
                          leading: Icon(Icons.copy_outlined),
                          title: Text('Duplicate'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _CardAction.delete,
                        child: ListTile(
                          leading: Icon(
                            Icons.delete_outline,
                            color: scheme.error,
                          ),
                          title: Text(
                            'Delete',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: 'Drag to rearrange',
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.drag_indicator,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (phaseCount > 0) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in preset.phases)
                        PhaseChip(phase: p, color: color),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                caption,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData phaseIcon(PhaseKind k) => switch (k) {
  PhaseKind.fixed => Icons.timer_outlined,
  PhaseKind.random => Icons.casino_outlined,
  PhaseKind.multiply => Icons.close,
};

/// Small tinted tag for one phase: icon, label and summary.
class PhaseChip extends StatelessWidget {
  const PhaseChip({super.key, required this.phase, required this.color});

  final Phase phase;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final summary = phaseSummary(phase);
    return EntryStrip(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(phaseIcon(phase.kind), size: 14),
          const SizedBox(width: 4),
          Text(
            phase.label.isEmpty ? summary : '${phase.label} · $summary',
            style: text.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
