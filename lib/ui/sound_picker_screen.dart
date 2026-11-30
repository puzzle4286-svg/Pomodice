// Pick an alert sound or vibration. Tapping an option selects it and plays
// a preview. Used from Settings (the global default) and the phase editor
// (per-phase override, with a "Default" option that follows Settings).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/preset.dart';
import '../platform/alerts.dart';
import 'home_screen.dart' show contentMaxWidth;

/// What the picker returns: the chosen option, or null for "Default".
/// The picker itself returns null when closed without saving.
typedef AlertChoice<T> = ({T? value});

/// Opens the picker over [options]. With [defaultValue] set (the phase
/// editor), a "Default" option comes first: it follows whatever the global
/// choice is, now and after it changes. Picking an option by name keeps it,
/// even if it happens to be the current default.
Future<AlertChoice<T>?> pickAlert<T extends Enum>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T) label,
  required void Function(T) preview,
  required T? selected,
  T? defaultValue,
}) => Navigator.of(context).push<AlertChoice<T>>(
  MaterialPageRoute(
    builder: (_) => _AlertPicker<T>(
      title: title,
      options: options,
      label: label,
      preview: preview,
      selected: selected,
      defaultValue: defaultValue,
    ),
  ),
);

Future<AlertChoice<AlertSound>?> pickSound(
  BuildContext context, {
  required AlertSound? selected,
  AlertSound? defaultSound,
  String title = 'Default sound',
}) => pickAlert<AlertSound>(
  context,
  title: title,
  // Per phase: Default, then None, then the sounds.
  options: [if (defaultSound != null) AlertSound.none, ...AlertSound.sounds],
  label: (s) => s.label,
  preview: playSound,
  selected: selected,
  defaultValue: defaultSound,
);

Future<AlertChoice<AlertVibration>?> pickVibration(
  BuildContext context, {
  required AlertVibration? selected,
  AlertVibration? defaultVibration,
  String title = 'Default vibration',
}) => pickAlert<AlertVibration>(
  context,
  title: title,
  options: [
    if (defaultVibration != null) AlertVibration.none,
    ...AlertVibration.patterns,
  ],
  label: (v) => v.label,
  preview: vibrate,
  selected: selected,
  defaultValue: defaultVibration,
);

class _AlertPicker<T extends Enum> extends StatefulWidget {
  const _AlertPicker({
    required this.title,
    required this.options,
    required this.label,
    required this.preview,
    required this.selected,
    required this.defaultValue,
  });

  final String title;
  final List<T> options;
  final String Function(T) label;
  final void Function(T) preview;
  final T? selected;
  final T? defaultValue;

  @override
  State<_AlertPicker<T>> createState() => _AlertPickerState<T>();
}

class _AlertPickerState<T extends Enum> extends State<_AlertPicker<T>> {
  /// Null = Default (only offered when [_AlertPicker.defaultValue] is set).
  late T? _selected =
      widget.selected ??
      (widget.defaultValue == null ? widget.options.first : null);

  void _choose(T? v) {
    if (v != _selected) HapticFeedback.selectionClick();
    setState(() => _selected = v);
    final play = v ?? widget.defaultValue;
    if (play != null) widget.preview(play);
  }

  void _save() => Navigator.pop(context, (value: _selected));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final def = widget.defaultValue;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              children: [
                if (def != null)
                  _option(theme, null, 'Default', widget.label(def)),
                for (final v in widget.options)
                  _option(theme, v, widget.label(v)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(ThemeData theme, T? v, String title, [String? subtitle]) {
    final selected = v == _selected;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      selected: selected,
      onTap: () => _choose(v),
    );
  }
}
