import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/settings.dart';
import '../app/theme/house_theme.dart';
import 'home_screen.dart' show contentMaxWidth;
import 'permissions_screen.dart';
import 'sound_picker_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListenableBuilder(
              listenable: s,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                children: [
                  const SettingsHeading('Theme'),
                  const SizedBox(height: 12),
                  const SettingsSubheading('Appearance'),
                  const SizedBox(height: 8),
                  SegmentedButton<AppearanceMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: AppearanceMode.light,
                        icon: Icon(Icons.light_mode_outlined),
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: AppearanceMode.dark,
                        icon: Icon(Icons.dark_mode_outlined),
                        label: Text('Dark'),
                      ),
                      ButtonSegment(
                        value: AppearanceMode.black,
                        icon: Icon(Icons.contrast),
                        label: Text('Black'),
                      ),
                    ],
                    selected: {s.appearance},
                    onSelectionChanged: (v) => s.appearance = v.first,
                  ),
                  const SizedBox(height: 16),
                  const SettingsSubheading('Style'),
                  const SizedBox(height: 8),
                  SegmentedButton<AppStyle>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: AppStyle.flat, label: Text('Flat')),
                      ButtonSegment(value: AppStyle.neon, label: Text('Neon')),
                      ButtonSegment(
                        value: AppStyle.grayscale,
                        label: Text('Grayscale'),
                      ),
                    ],
                    selected: {s.style},
                    onSelectionChanged: (v) => s.style = v.first,
                  ),
                  const SizedBox(height: 16),
                  const SettingsSubheading('Accent'),
                  const SizedBox(height: 8),
                  if (s.style.colourless)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Accent colors have no effect with Grayscale. Your choice is kept for Flat and Neon.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: AccentPalette.values.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, i) {
                        final a = AccentPalette.values[i];
                        final selected = a == s.accent;
                        final c = Color(a.seed);
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: '${a.label} accent',
                          excludeSemantics: true,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              if (!selected) HapticFeedback.selectionClick();
                              s.accent = a;
                            },
                            child: Column(
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOut,
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: c,
                                    shape: BoxShape.circle,
                                    border: selected
                                        ? Border.all(
                                            color: theme.colorScheme.onSurface,
                                            width: 3,
                                          )
                                        : null,
                                  ),
                                  child: selected
                                      ? Icon(Icons.check, color: onColor(c))
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  a.label,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                  const SettingsHeading('Alerts'),
                  const SizedBox(height: 12),
                  const SettingsSubheading('Sound'),
                  const SizedBox(height: 8),
                  _TimingChoice(
                    value: s.soundTiming,
                    onChanged: (v) => s.soundTiming = v,
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: s.sound,
                    leading: const Icon(Icons.music_note_outlined),
                    title: const Text('Default sound'),
                    subtitle: Text(
                      '${s.alertSound.label} · phases can choose their own',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final r = await pickSound(
                        context,
                        selected: s.alertSound,
                      );
                      if (r?.value case final chosen?) s.alertSound = chosen;
                    },
                  ),
                  const SizedBox(height: 16),
                  const SettingsSubheading('Vibration'),
                  const SizedBox(height: 8),
                  _TimingChoice(
                    value: s.vibrateTiming,
                    onChanged: (v) => s.vibrateTiming = v,
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: s.vibrateTiming != AlertTiming.off,
                    leading: const Icon(Icons.vibration),
                    title: const Text('Default vibration'),
                    subtitle: Text(
                      '${s.alertVibration.label} · phases can choose their own',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final r = await pickVibration(
                        context,
                        selected: s.alertVibration,
                      );
                      if (r?.value case final chosen?) {
                        s.alertVibration = chosen;
                      }
                    },
                  ),
                  const SizedBox(height: 24),
                  const SettingsHeading('Phone'),
                  const SizedBox(height: 4),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.verified_user_outlined),
                    title: const Text('Permissions'),
                    subtitle: const Text('What Randoro needs and why'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PermissionsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  const Divider(),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.info_outline),
                    title: Text('Randoro'),
                    subtitle: Text(
                      'Version 0.1.1\nAll data is stored only on this device.',
                    ),
                    isThreeLine: true,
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

/// Off · Phase start · Phase end, for sound and for vibration.
class _TimingChoice extends StatelessWidget {
  const _TimingChoice({required this.value, required this.onChanged});

  final AlertTiming value;
  final ValueChanged<AlertTiming> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<AlertTiming>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(
          value: AlertTiming.off,
          icon: Icon(Icons.block),
          label: Text('Off'),
        ),
        ButtonSegment(
          value: AlertTiming.start,
          icon: Icon(Icons.play_arrow_outlined),
          label: Text('Phase start'),
        ),
        ButtonSegment(
          value: AlertTiming.end,
          icon: Icon(Icons.flag_outlined),
          label: Text('Phase end'),
        ),
      ],
      selected: {value},
      onSelectionChanged: (v) => onChanged(v.first),
    );
  }
}
