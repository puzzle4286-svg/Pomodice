import 'package:flutter/material.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'preset_editor_screen.dart';
import 'settings_screen.dart';
import 'swipe_actions.dart';
import 'timer_screen.dart';

/// Widest the content column gets on desktop.
const double contentMaxWidth = 720;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final store = scope.store;
    final theme = Theme.of(context);
    if (store.presets.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !scope.settings.takeHint('home-gestures')) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 6),
            content: Text(
              'Tap a timer to start it, long-press to edit. '
              'Swipe right to duplicate, left to delete.',
            ),
          ),
        );
      });
    }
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
                              itemBuilder: (context, i) {
                                final p = presets[i];
                                return SwipeActions(
                                  key: ValueKey(p.id),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 6,
                                  ),
                                  onDuplicate: () => store.duplicate(p),
                                  confirmDelete: () => confirmDeleteDialog(
                                    context,
                                    title: 'Delete ${p.name}?',
                                    message:
                                        'The timer and all its phases will be removed.',
                                  ),
                                  onDelete: () => store.delete(p.id),
                                  child: PresetCard(
                                    preset: p,
                                    index: i,
                                    onStart: () => _start(context, p),
                                    onEdit: () => _openEditor(context, p),
                                  ),
                                );
                              },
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
}

class PresetCard extends StatelessWidget {
  const PresetCard({
    super.key,
    required this.preset,
    required this.index,
    required this.onStart,
    required this.onEdit,
  });

  final Preset preset;
  final int index;
  final VoidCallback onStart;
  final VoidCallback onEdit;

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
