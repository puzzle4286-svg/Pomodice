// Swipe right to duplicate, swipe left to delete (after confirming).
// Used for timer cards and phase rows; works with touch and mouse drag.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SwipeActions extends StatelessWidget {
  const SwipeActions({
    required super.key,
    required this.child,
    required this.onDuplicate,
    required this.confirmDelete,
    required this.onDelete,
    this.margin = EdgeInsets.zero,
    this.radius = 12,
  });

  final Widget child;
  final VoidCallback onDuplicate;

  /// Asks the user; true deletes.
  final Future<bool> Function() confirmDelete;
  final VoidCallback onDelete;

  /// Matches the child's outer margin so the backgrounds line up with it.
  final EdgeInsets margin;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget bg({
      required Color color,
      required Color fg,
      required IconData icon,
      required String label,
      required Alignment align,
    }) => Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      alignment: align,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: fg),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg),
          ),
        ],
      ),
    );

    return Dismissible(
      key: key!,
      background: bg(
        color: scheme.primaryContainer,
        fg: scheme.onPrimaryContainer,
        icon: Icons.copy_outlined,
        label: 'Duplicate',
        align: Alignment.centerLeft,
      ),
      secondaryBackground: bg(
        color: scheme.error,
        fg: scheme.onError,
        icon: Icons.delete_outline,
        label: 'Delete',
        align: Alignment.centerRight,
      ),
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.3,
        DismissDirection.endToStart: 0.3,
      },
      confirmDismiss: (direction) async {
        HapticFeedback.selectionClick();
        if (direction == DismissDirection.startToEnd) {
          onDuplicate();
          return false; // the original snaps back
        }
        return confirmDelete();
      },
      onDismissed: (_) => onDelete(),
      child: child,
    );
  }
}

/// "Delete X?" with Cancel and a red Delete. True when confirmed.
Future<bool> confirmDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(message),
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
  return ok == true;
}
