// Pick an alert sound. Tapping a sound selects it and plays a preview.
// Used from Settings (global sound) and the phase editor (per-phase
// override, with a "Default" option that follows the global sound).

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/preset.dart';
import 'home_screen.dart' show contentMaxWidth;

/// Plays alert sounds; one shared player so previews don't overlap.
class SoundPlayer {
  SoundPlayer._();
  static final instance = SoundPlayer._();

  AudioPlayer? _player;

  Future<void> play(AlertSound sound) async {
    try {
      final p = _player ??= AudioPlayer();
      await p.stop();
      await p.play(AssetSource(sound.asset));
    } catch (e) {
      debugPrint('Could not play ${sound.name}: $e');
      SystemSound.play(SystemSoundType.alert);
    }
  }
}

/// What the picker returns: the chosen sound, or null for the default
/// (the global sound). The picker itself returns null when closed
/// without saving.
typedef SoundChoice = ({AlertSound? sound});

/// Opens the picker. With [defaultSound] set (the phase editor), a
/// "Default" option comes first: it follows whatever the global sound is,
/// now and after it changes. Picking a sound by name keeps that sound,
/// even if it happens to be the current default.
Future<SoundChoice?> pickSound(
  BuildContext context, {
  required AlertSound? selected,
  AlertSound? defaultSound,
  String title = 'Default sound',
}) => Navigator.of(context).push<SoundChoice>(
  MaterialPageRoute(
    builder: (_) => _SoundPicker(
      selected: selected,
      defaultSound: defaultSound,
      title: title,
    ),
  ),
);

class _SoundPicker extends StatefulWidget {
  const _SoundPicker({
    required this.selected,
    required this.defaultSound,
    required this.title,
  });

  final AlertSound? selected;
  final AlertSound? defaultSound;
  final String title;

  @override
  State<_SoundPicker> createState() => _SoundPickerState();
}

class _SoundPickerState extends State<_SoundPicker> {
  /// Null = Default (only offered when [_SoundPicker.defaultSound] is set).
  late AlertSound? _selected =
      widget.selected ??
      (widget.defaultSound == null ? AlertSound.values.first : null);

  void _choose(AlertSound? s) {
    if (s != _selected) HapticFeedback.selectionClick();
    setState(() => _selected = s);
    final play = s ?? widget.defaultSound;
    if (play != null) SoundPlayer.instance.play(play);
  }

  void _save() => Navigator.pop(context, (sound: _selected));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final def = widget.defaultSound;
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
                if (def != null) _option(theme, null, 'Default', def.label),
                for (final s in AlertSound.values) _option(theme, s, s.label),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(
    ThemeData theme,
    AlertSound? s,
    String title, [
    String? subtitle,
  ]) {
    final selected = s == _selected;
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
      onTap: () => _choose(s),
    );
  }
}
