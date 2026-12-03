import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../data/preset_store.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'preset_editor_screen.dart';
import 'settings_screen.dart';
import 'curfinity.dart';
import 'steps_editor.dart' show roundsIcon;
import '../platform/window.dart';
import 'layout.dart';
import 'swipe_actions.dart';
import 'timer_screen.dart';

/// Widest the content column gets on desktop.
const double contentMaxWidth = 720;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final theme = Theme.of(context);
    // Ctrl+N makes a new timer.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _openEditor(context, null),
      },
      child: Focus(autofocus: true, child: _scaffold(context, store, theme)),
    );
  }

  Widget _scaffold(BuildContext context, PresetStore store, ThemeData theme) {
    final size = MediaQuery.sizeOf(context);
    // Small window: a small add button that doesn't cover the cards, and
    // a slimmer header.
    final compact = size.width < 360 || size.height < 400;
    final tooltip = isMobilePlatform ? 'New timer' : 'New timer (Ctrl+N)';
    return Scaffold(
      floatingActionButton: compact
          ? FloatingActionButton.small(
              tooltip: tooltip,
              onPressed: () => _openEditor(context, null),
              child: const Icon(Icons.add),
            )
          : FloatingActionButton.extended(
              tooltip: isMobilePlatform ? null : tooltip,
              onPressed: () => _openEditor(context, null),
              icon: const Icon(Icons.add),
              label: const Text('New timer'),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wideMaxWidth),
            child: ListenableBuilder(
              listenable: store,
              builder: (context, _) {
                final presets = store.presets;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: compact
                          ? const EdgeInsets.fromLTRB(12, 4, 0, 0)
                          : const EdgeInsets.fromLTRB(20, 16, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pomodice',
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
                                if (size.height >= 300)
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
                          if (isDesktop) const PinButton(),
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
                          : _columns(context, presets.length) > 1
                          ? _grid(context, presets)
                          : Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: contentMaxWidth,
                                ),
                                child: ReorderableListView.builder(
                                  buildDefaultDragHandles: false,
                                  padding: EdgeInsets.only(
                                    bottom: compact ? 64 : 96,
                                  ),
                                  itemCount: presets.length,
                                  onReorderItem: store.reorder,
                                  itemBuilder: (context, i) {
                                    final p = presets[i];
                                    return _item(context, p, i);
                                  },
                                ),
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

  /// One card with swipe and right-click actions. [handle] replaces the
  /// list's drag handle (the grid drags differently).
  Widget _item(
    BuildContext context,
    Preset p,
    int i, {
    Widget Function(Widget icon)? handle,
  }) {
    final store = AppScope.of(context).store;
    return SwipeActions(
      key: ValueKey(p.id),
      margin: EdgeInsets.symmetric(
        horizontal: isNarrow(context) ? 8 : 16,
        vertical: 6,
      ),
      onEdit: () => _openEditor(context, p),
      onDuplicate: () => store.duplicate(p),
      confirmDelete: () => confirmDeleteDialog(
        context,
        title: 'Delete ${p.name}?',
        message: 'The timer and all its phases will be removed.',
      ),
      onDelete: () => store.delete(p.id),
      child: PresetCard(
        preset: p,
        index: i,
        onStart: () => _start(context, p),
        onEdit: () => _openEditor(context, p),
        handle: handle,
      ),
    );
  }

  /// Cards per row: as many as fit at [cardMinWidth], but never more
  /// than there are cards, so they always fill the width.
  static int _columns(BuildContext context, int count) {
    final width = MediaQuery.sizeOf(context).width.clamp(0, wideMaxWidth);
    return (width / cardMinWidth).floor().clamp(1, count.clamp(1, 6));
  }

  /// Wide screens: cards in rows filling the width. Drag a card's handle
  /// onto another card to put it there.
  Widget _grid(BuildContext context, List<Preset> presets) {
    final store = AppScope.of(context).store;
    return LayoutBuilder(
      builder: (context, box) {
        final cols = _columns(context, presets.length);
        final cellWidth = box.maxWidth / cols;
        Widget cell(int i) {
          final p = presets[i];
          return DragTarget<int>(
            onWillAcceptWithDetails: (d) => d.data != i,
            onAcceptWithDetails: (d) => store.reorder(d.data, i),
            builder: (context, candidates, _) => AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              opacity: candidates.isEmpty ? 1 : 0.5,
              child: _item(
                context,
                p,
                i,
                handle: (icon) => Draggable<int>(
                  data: i,
                  feedback: SizedBox(
                    width: cellWidth,
                    child: Opacity(
                      opacity: 0.9,
                      child: PresetCard(
                        preset: p,
                        index: i,
                        onStart: () {},
                        onEdit: () {},
                        handle: (icon) => icon,
                      ),
                    ),
                  ),
                  childWhenDragging: Opacity(opacity: 0.3, child: icon),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: icon,
                  ),
                ),
              ),
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (var r = 0; r < presets.length; r += cols)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Every card the same width; a short last row keeps
                    // its empty slots.
                    for (var i = r; i < r + cols; i++)
                      Expanded(
                        child: i < presets.length
                            ? cell(i)
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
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
    this.handle,
  });

  final Preset preset;
  final int index;
  final VoidCallback onStart;
  final VoidCallback onEdit;

  /// Wraps the drag icon; defaults to the list's reorder listener.
  final Widget Function(Widget icon)? handle;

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
        formatRunRange(ranges.low, ranges.high, endless: ranges.endless),
    ].join(' · ');

    // Curfinity when the timer or any of its groups is endless.
    final rounds = preset.endless ? 0 : preset.repeat;
    final repeatText = switch (preset.repeat) {
      0 => 'Endless',
      _ when rounds == 0 => 'Has an endless group',
      1 => 'Runs once',
      final n => 'Runs $n times',
    };

    return Card(
      margin: EdgeInsets.symmetric(
        horizontal: isNarrow(context) ? 8 : 16,
        vertical: 6,
      ),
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
                  Tooltip(
                    message: repeatText,
                    child: Semantics(
                      label: repeatText,
                      excludeSemantics: true,
                      child: Icon(
                        roundsIcon(rounds),
                        color: color,
                        size: 22,
                        shadows: Neon.textGlow(context, color),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      preset.name,
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  (handle ??
                      (icon) => ReorderableDragStartListener(
                        index: index,
                        child: icon,
                      ))(
                    Tooltip(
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
                      for (final s in preset.steps)
                        PhaseChip(step: s, color: color),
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

/// Small tinted tag for one phase or group: icon, label and summary.
class PhaseChip extends StatelessWidget {
  const PhaseChip({super.key, required this.step, required this.color});

  final TimerStep step;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (icon, summary) = switch (step) {
      PhaseGroup(:final repeat) => (
        roundsIcon(repeat == 1 ? 2 : repeat),
        repeat == 0 ? '∞' : '× $repeat',
      ),
      final Phase p => (phaseIcon(p.kind), phaseSummary(p)),
    };
    final label = step.label.isEmpty && step is PhaseGroup
        ? 'Group'
        : step.label;
    return EntryStrip(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14),
          const SizedBox(width: 4),
          Flexible(
            child: Text.rich(
              curfinitySpan(label.isEmpty ? summary : '$label · $summary'),
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Desktop: keeps the window above other windows. On the home and timer
/// screens.
class PinButton extends StatelessWidget {
  const PinButton({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => IconButton(
        tooltip: s.alwaysOnTop
            ? 'Stop keeping on top (P)'
            : 'Keep on top of other windows (P)',
        isSelected: s.alwaysOnTop,
        icon: const Icon(Icons.push_pin_outlined),
        selectedIcon: const Icon(Icons.push_pin),
        onPressed: () => s.alwaysOnTop = !s.alwaysOnTop,
      ),
    );
  }
}
