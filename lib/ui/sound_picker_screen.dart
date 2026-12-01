// Pick an alert sound or vibration. Tapping an option selects it and plays
// a preview. Used from Settings (the global default) and the phase editor
// (per-phase override, with a "Default" option that follows Settings).
//
// From Settings the list can also be rearranged (drag the handle), and
// sounds can be added from a file, renamed and deleted. The order is used
// in both places; the phase editor only picks.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/settings.dart';
import '../data/sound_files.dart';
import '../models/preset.dart';
import '../platform/alerts.dart';
import 'home_screen.dart' show contentMaxWidth;
import 'vibration_recorder.dart';

/// What the picker returns: the chosen option, or null for "Default".
/// The picker itself returns null when closed without saving.
typedef AlertChoice<T> = ({T? value});

/// Settings-only list editing. Changes apply straight away.
class _Manage<T> {
  const _Manage({
    required this.reorder,
    this.add,
    this.addLabel = 'Add',
    this.edit,
    this.editable,
  });

  /// Saves the new order of every option.
  final void Function(List<T>) reorder;

  /// Adds a new option; returns nothing (the list rebuilds).
  final Future<void> Function(BuildContext)? add;
  final String addLabel;

  /// Renames or deletes [T].
  final Future<void> Function(BuildContext, T)? edit;
  final bool Function(T)? editable;
}

/// Opens the picker over [options] (read again whenever [settings]
/// changes). With [defaultValue] set (the phase editor), a "Default"
/// option comes first: it follows whatever the global choice is, now and
/// after it changes. Picking an option by name keeps it, even if it
/// happens to be the current default.
Future<AlertChoice<T>?> _pickAlert<T extends Object>(
  BuildContext context, {
  required String title,
  required List<T> Function() options,
  required String Function(T) label,
  required void Function(T) preview,
  required T? selected,
  T? defaultValue,
  _Manage<T>? manage,
  String? hint,
}) {
  final settings = AppScope.of(context).settings;
  return Navigator.of(context).push<AlertChoice<T>>(
    MaterialPageRoute(
      builder: (_) => _AlertPicker<T>(
        settings: settings,
        title: title,
        options: options,
        label: label,
        preview: preview,
        selected: selected,
        defaultValue: defaultValue,
        manage: manage,
        hint: hint,
      ),
    ),
  );
}

/// Sound by id (see [AppSettings.soundById]). From Settings (no
/// [defaultSound]) the list can be rearranged and sounds added.
Future<AlertChoice<String>?> pickSound(
  BuildContext context, {
  required String? selected,
  String? defaultSound,
  String title = 'Default sound',
}) {
  final s = AppScope.of(context).settings;
  String label(String id) => s.soundById(id)?.label ?? 'Missing sound';
  return _pickAlert<String>(
    context,
    title: title,
    // Per phase: Default, then None, then the sounds.
    options: () => [
      if (defaultSound != null) AlertSound.none.name,
      for (final o in s.sounds) o.id,
    ],
    label: label,
    preview: (id) => playSound(s.soundFor(id)),
    selected: selected,
    defaultValue: defaultSound,
    hint: defaultSound != null ? null : 'Sounds are limited to 5 seconds.',
    manage: defaultSound != null
        ? null
        : _Manage(
            reorder: (ids) => s.soundOrder = ids,
            add: (context) => _addSound(context, s),
            addLabel: 'Add sound',
            editable: (id) => s.soundById(id)?.custom != null,
            edit: (context, id) async {
              final c = s.soundById(id)?.custom;
              if (c == null) return;
              await _editCustom(
                context,
                kind: 'sound',
                label: c.label,
                rename: (l) => s.renameSound(id, l),
                delete: () => s.deleteSound(id),
              );
            },
          ),
  );
}

/// Vibration by id (see [AppSettings.vibrationById]). From Settings (no
/// [defaultVibration]) the list can be rearranged and new ones recorded.
Future<AlertChoice<String>?> pickVibration(
  BuildContext context, {
  required String? selected,
  String? defaultVibration,
  String title = 'Default vibration',
}) {
  final s = AppScope.of(context).settings;
  return _pickAlert<String>(
    context,
    title: title,
    options: () => [
      if (defaultVibration != null) AlertVibration.none.name,
      for (final o in s.vibrations) o.id,
    ],
    label: (id) => s.vibrationById(id)?.label ?? 'Missing vibration',
    preview: (id) => vibrate(s.vibrationFor(id)),
    selected: selected,
    defaultValue: defaultVibration,
    hint: defaultVibration != null
        ? null
        : 'Vibrations are limited to 5 seconds.',
    manage: defaultVibration != null
        ? null
        : _Manage(
            reorder: (ids) => s.vibrationOrder = ids,
            add: (context) => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => VibrationRecorder(settings: s)),
            ),
            addLabel: 'New vibration',
            editable: (id) => s.vibrationById(id)?.custom != null,
            edit: (context, id) async {
              final c = s.vibrationById(id)?.custom;
              if (c == null) return;
              await _editCustom(
                context,
                kind: 'vibration',
                label: c.label,
                rename: (l) => s.renameVibration(id, l),
                delete: () async => s.deleteVibration(id),
              );
            },
          ),
  );
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// Picks a file, asks for a name and adds it.
Future<void> _addSound(BuildContext context, AppSettings s) async {
  try {
    final picked = await soundFiles.pick();
    if (picked == null || !context.mounted) return;
    final dot = picked.name.lastIndexOf('.');
    final suggested = dot > 0 ? picked.name.substring(0, dot) : picked.name;
    final label = await _askName(
      context,
      title: 'Name this sound',
      initial: suggested,
      action: 'Add',
      helper: 'Plays for 5 seconds at most.',
    );
    if (label == null) return;
    final sound = await s.addSound(
      label: label,
      fileName: picked.name,
      bytes: picked.bytes,
    );
    if (context.mounted) _snack(context, 'Added ${sound.label}');
  } catch (e) {
    if (context.mounted) _snack(context, 'Could not add that sound: $e');
  }
}

/// Rename, or delete after a confirm, a custom [kind] ("sound").
Future<void> _editCustom(
  BuildContext context, {
  required String kind,
  required String label,
  required void Function(String) rename,
  required Future<void> Function() delete,
}) async {
  final name = await _askName(
    context,
    title: 'Edit $kind',
    initial: label,
    action: 'Save',
    onDelete: () async {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text('Delete $label?'),
          content: Text('Phases that use it go back to the default $kind.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (yes != true) return false;
      try {
        await delete();
      } catch (e) {
        if (context.mounted) _snack(context, 'Could not delete that: $e');
      }
      return true;
    },
  );
  if (name != null && name != label) rename(name);
}

/// A name dialog. Returns the trimmed name, or null when cancelled (or
/// after [onDelete] returned true).
Future<String?> _askName(
  BuildContext context, {
  required String title,
  required String initial,
  required String action,
  String? helper,
  Future<bool> Function()? onDelete,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    title: title,
    initial: initial,
    action: action,
    helper: helper,
    onDelete: onDelete,
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.action,
    this.helper,
    this.onDelete,
  });

  final String title;
  final String initial;
  final String action;
  final String? helper;
  final Future<bool> Function()? onDelete;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final v = _name.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 30,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Name',
          helperText: widget.helper,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (widget.onDelete case final delete?)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            onPressed: () async {
              if (await delete() && context.mounted) Navigator.pop(context);
            },
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (_, _) => FilledButton(
            onPressed: _name.text.trim().isEmpty ? null : _save,
            child: Text(widget.action),
          ),
        ),
      ],
    );
  }
}

class _AlertPicker<T extends Object> extends StatefulWidget {
  const _AlertPicker({
    required this.settings,
    required this.title,
    required this.options,
    required this.label,
    required this.preview,
    required this.selected,
    required this.defaultValue,
    required this.manage,
    required this.hint,
  });

  final AppSettings settings;
  final String title;
  final List<T> Function() options;
  final String Function(T) label;
  final void Function(T) preview;
  final T? selected;
  final T? defaultValue;
  final _Manage<T>? manage;
  final String? hint;

  @override
  State<_AlertPicker<T>> createState() => _AlertPickerState<T>();
}

class _AlertPickerState<T extends Object> extends State<_AlertPicker<T>> {
  /// Null = Default (only offered when [_AlertPicker.defaultValue] is set).
  late T? _selected =
      widget.selected ??
      (widget.defaultValue == null ? widget.options().first : null);

  void _choose(T? v) {
    if (v != _selected) HapticFeedback.selectionClick();
    setState(() => _selected = v);
    final play = v ?? widget.defaultValue;
    if (play != null) widget.preview(play);
  }

  void _save() => Navigator.pop(context, (value: _selected));

  @override
  Widget build(BuildContext context) {
    final manage = widget.manage;
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final options = widget.options();
        // A deleted choice falls back to the first one.
        if (_selected != null && !options.contains(_selected)) {
          _selected = widget.defaultValue == null ? options.first : null;
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
          floatingActionButton: switch (manage) {
            _Manage(:final add?, :final addLabel) =>
              FloatingActionButton.extended(
                onPressed: () => add(context),
                icon: const Icon(Icons.add),
                label: Text(addLabel),
              ),
            _ => null,
          },
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                child: manage == null
                    ? _plainList(context, options)
                    : _reorderList(context, options, manage),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget? _hint(BuildContext context) {
    final hint = widget.hint;
    if (hint == null) return null;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Text(
        hint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _plainList(BuildContext context, List<T> options) {
    final def = widget.defaultValue;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      children: [
        ?_hint(context),
        if (def != null)
          _option(context, null, 'Default', subtitle: widget.label(def)),
        for (final v in options) _option(context, v, widget.label(v)),
      ],
    );
  }

  Widget _reorderList(
    BuildContext context,
    List<T> options,
    _Manage<T> manage,
  ) => ReorderableListView.builder(
    // Room under the last row for the Add button.
    padding: EdgeInsets.fromLTRB(8, 8, 8, manage.add == null ? 8 : 88),
    buildDefaultDragHandles: false,
    header: _hint(context),
    itemCount: options.length,
    onReorderItem: (from, to) {
      HapticFeedback.selectionClick();
      final list = List.of(options);
      list.insert(to, list.removeAt(from));
      manage.reorder(list);
    },
    itemBuilder: (context, i) {
      final v = options[i];
      final editable = manage.editable?.call(v) ?? false;
      return _option(
        context,
        v,
        widget.label(v),
        key: ValueKey(v),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editable)
              IconButton(
                tooltip: 'Edit ${widget.label(v)}',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => manage.edit!(context, v),
              ),
            ReorderableDragStartListener(
              index: i,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.drag_handle,
                  semanticLabel: 'Drag to move ${widget.label(v)}',
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _option(
    BuildContext context,
    T? v,
    String title, {
    String? subtitle,
    Key? key,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    final selected = v == _selected;
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: trailing,
      selected: selected,
      onTap: () => _choose(v),
    );
  }
}
