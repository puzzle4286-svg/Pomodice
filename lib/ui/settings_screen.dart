import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import 'home_screen.dart' show contentMaxWidth;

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
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sound'),
                    subtitle: const Text('Chime when a phase ends'),
                    value: s.sound,
                    onChanged: (v) => s.sound = v,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Vibrate'),
                    subtitle: const Text('On phones, buzz when a phase ends'),
                    value: s.vibrate,
                    onChanged: (v) => s.vibrate = v,
                  ),
                  const SizedBox(height: 32),
                  const Divider(),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.info_outline),
                    title: Text('Randoro'),
                    subtitle: Text(
                      'Version 0.1.0\nAll data is stored only on this device.',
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
