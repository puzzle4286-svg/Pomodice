import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../app/settings.dart';
import '../app/theme/house_theme.dart';
import 'backup_section.dart';
import 'expandable_wrap.dart';
import 'home_screen.dart' show contentMaxWidth;
import 'layout.dart';
import 'macros_section.dart';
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
        child: ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            final left = <Widget>[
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
              // Icons only where there is room for them (not in a tiny
              // desktop window).
              LayoutBuilder(
                builder: (context, box) {
                  final icons = box.maxWidth >= 300;
                  Widget? icon(IconData i) => icons ? Icon(i) : null;
                  return SegmentedButton<AppStyle>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: AppStyle.flat,
                        icon: icon(Icons.square_outlined),
                        label: const Text('Flat'),
                      ),
                      ButtonSegment(
                        value: AppStyle.neon,
                        icon: icon(Icons.auto_awesome_outlined),
                        label: const Text('Neon'),
                      ),
                      ButtonSegment(
                        value: AppStyle.grayscale,
                        icon: icon(Icons.gradient),
                        label: const Text('Grayscale'),
                      ),
                    ],
                    selected: {s.style},
                    onSelectionChanged: (v) => s.style = v.first,
                  );
                },
              ),
              if (defaultTargetPlatform == TargetPlatform.android)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'The app icon follows the style. It changes after you '
                    'leave the app.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              ExpandableWrap(
                label: 'Accent color',
                // Same look as the Appearance and Style subheadings.
                labelStyle: theme.textTheme.titleSmall?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                itemExtent: 56,
                selectedIndex: AccentPalette.values.indexOf(s.accent),
                children: [
                  for (final a in AccentPalette.values)
                    _AccentSwatch(
                      accent: a,
                      selected: a == s.accent,
                      onTap: () {
                        if (a != s.accent) HapticFeedback.selectionClick();
                        s.accent = a;
                      },
                    ),
                ],
              ),
              if (s.style.colourless)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Accent colors have no effect with Grayscale. Your choice is kept for Flat and Neon.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const SettingsSubheading('Timer shape'),
              const SizedBox(height: 8),
              SegmentedButton<TimerShape>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: TimerShape.rounded,
                    icon: Icon(Icons.crop_square_rounded),
                    label: Text('Rounded'),
                  ),
                  ButtonSegment(
                    value: TimerShape.circle,
                    icon: Icon(Icons.circle_outlined),
                    label: Text('Circle'),
                  ),
                ],
                selected: {s.timerShape},
                onSelectionChanged: (v) => s.timerShape = v.first,
              ),
              const SizedBox(height: 16),
              const SettingsSubheading('Minimal mode'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'While running, show only the phase name, which phase '
                  'it is and the buttons',
                ),
                value: s.minimal,
                onChanged: (v) => s.minimal = v,
              ),
            ];
            // Progress counts as New phase on desktop (see below).
            final notifications =
                !isMobilePlatform &&
                    s.notifications == NotificationMode.progress
                ? NotificationMode.phase
                : s.notifications;
            final right = <Widget>[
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
                  '${s.soundFor(null).label} · phases can choose their own',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final r = await pickSound(context, selected: s.alertSound);
                  if (r?.value case final chosen?) s.alertSound = chosen;
                },
              ),
              const SizedBox(height: 16),
              const SettingsSubheading('Vibration'),
              const SizedBox(height: 8),
              if (!isMobilePlatform)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Vibration has no effect on desktop. Your choice is '
                    'kept for phones.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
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
                  '${s.vibrationFor(null).label} · phases can choose their own',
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
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(child: SettingsSubheading('Macros')),
                  IconButton(
                    tooltip: 'About macros',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.info_outline),
                    onPressed: () => showMacroInfo(context),
                  ),
                ],
              ),
              if (!isMobilePlatform)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Macros have no effect on desktop. Your choice is kept '
                    'for phones.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              _TimingChoice(
                value: s.macroTiming,
                onChanged: (v) => s.macroTiming = v,
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: s.macroTiming != AlertTiming.off,
                leading: const Icon(Icons.bolt_outlined),
                title: const Text('Macros'),
                subtitle: Text(
                  '${switch (s.macros.length) {
                    0 => 'None yet',
                    1 => '1 macro',
                    final n => '$n macros',
                  }} · phases choose their own',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const MacrosScreen())),
              ),
              const SizedBox(height: 16),
              const SettingsSubheading('Notifications'),
              const SizedBox(height: 8),
              SegmentedButton<NotificationMode>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(
                    value: NotificationMode.off,
                    icon: Icon(Icons.notifications_off_outlined),
                    label: Text('Off'),
                  ),
                  const ButtonSegment(
                    value: NotificationMode.phase,
                    icon: Icon(Icons.notifications_active_outlined),
                    label: Text('New phase'),
                  ),
                  // Desktop notifications can't show a live countdown,
                  // so Progress would be the same as New phase there.
                  ButtonSegment(
                    value: NotificationMode.progress,
                    icon: const Icon(Icons.timelapse),
                    label: const Text('Progress'),
                    enabled: isMobilePlatform,
                    tooltip: isMobilePlatform ? null : 'Phone only',
                  ),
                ],
                selected: {notifications},
                onSelectionChanged: (v) => s.notifications = v.first,
              ),
              const SizedBox(height: 8),
              Text(
                switch (notifications) {
                  NotificationMode.off =>
                    isMobilePlatform
                        ? 'Android still keeps a small, collapsed notice while '
                              'a timer runs; it is what keeps the timer going '
                              'in the background.'
                        : 'No notifications.',
                  NotificationMode.phase =>
                    isMobilePlatform
                        ? 'Pops up each time a new phase starts while Pomodice '
                              'is in the background.'
                        : 'Shows a notification each time a new phase starts '
                              'while Pomodice isn\'t the front window. Progress '
                              '(a live countdown) is phone only.',
                  NotificationMode.progress =>
                    'Always shows the current phase, its countdown and '
                        'a progress bar.',
                },
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (isMobilePlatform)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Notifications are still under development and may not '
                    'always show up as expected.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              const BackupSection(),
              if (isMobilePlatform) ...[
                const SizedBox(height: 24),
                const SettingsHeading('Phone'),
                const SizedBox(height: 4),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.verified_user_outlined),
                  title: const Text('Permissions'),
                  subtitle: const Text('What Pomodice needs and why'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const PermissionsScreen(),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              const Divider(),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline),
                title: Text('Pomodice'),
                subtitle: Text(
                  'Version 0.2.0\nAll data is stored only on this device.',
                ),
                isThreeLine: true,
              ),
            ];
            if (isWide(context)) {
              return WideColumns(
                left: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 0, 32),
                  children: left,
                ),
                right: ListView(
                  padding: const EdgeInsets.fromLTRB(0, 8, 16, 32),
                  children: right,
                ),
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  children: [...left, const SizedBox(height: 24), ...right],
                ),
              ),
            );
          },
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

/// 48 px accent circle with its name underneath.
class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AccentPalette accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = Color(accent.seed);
    return Semantics(
      button: true,
      selected: selected,
      label: '${accent.label} accent',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 56,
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
                      ? Border.all(color: theme.colorScheme.onSurface, width: 3)
                      : null,
                ),
                child: selected ? Icon(Icons.check, color: onColor(c)) : null,
              ),
              const SizedBox(height: 4),
              Text(
                accent.label,
                style: theme.textTheme.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
