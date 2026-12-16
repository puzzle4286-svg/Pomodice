// What Pomodice needs from the phone, whether each is allowed, and why.
// Tapping one that isn't allowed opens the phone's own dialog or page.
// Re-checks when you come back from the phone's settings.

import 'package:flutter/material.dart';

import '../platform/alerts.dart';
import '../platform/app_blocker.dart';
import 'home_screen.dart' show contentMaxWidth;

class _Permission {
  const _Permission({
    required this.key,
    required this.icon,
    required this.title,
    required this.why,
    this.request,
  });

  /// Key in [permissionStatus].
  final String key;
  final IconData icon;
  final String title;
  final String why;

  /// Null: granted automatically by Android, nothing to ask.
  final Future<void> Function()? request;
}

const _permissions = [
  _Permission(
    key: 'notifications',
    icon: Icons.notifications_outlined,
    title: 'Notifications',
    why:
        'Shows the running timer and its countdown while the app is in the '
        'background, and lets you jump back to it.',
    request: requestNotifications,
  ),
  _Permission(
    key: 'battery',
    icon: Icons.battery_charging_full_outlined,
    title: 'Unrestricted battery use',
    why:
        'Stops the phone\'s battery saver from pausing a long timer while the '
        'screen is off.',
    request: requestBatteryUnrestricted,
  ),
  _Permission(
    key: 'appBlocking',
    icon: Icons.block,
    title: 'App blocking',
    why:
        'Closes the apps a phase blocks while it runs (an accessibility '
        'service that only sees which app is open). If Android says it is '
        'restricted, allow restricted settings in Pomodice\'s App info first.',
    request: _openAccessibility,
  ),
  _Permission(
    key: 'background',
    icon: Icons.layers_outlined,
    title: 'Run in the background',
    why: 'Keeps the timer counting when you switch apps.',
  ),
  _Permission(
    key: 'wakeLock',
    icon: Icons.bedtime_outlined,
    title: 'Keep running with the screen off',
    why: 'Keeps the timer, sounds and vibration going while the phone sleeps.',
  ),
  _Permission(
    key: 'vibrate',
    icon: Icons.vibration,
    title: 'Vibration',
    why: 'Buzzes when a phase starts or ends.',
  ),
];

Future<void> _openAccessibility() => blocker.setUp();

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  Map<String, bool>? _status;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings page: show the new state.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await permissionStatus();
    if (!mounted) return;
    setState(() {
      _status = s;
      _loaded = true;
    });
  }

  Future<void> _ask(_Permission p) async {
    await p.request?.call();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Permissions')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: !_loaded
                ? const SizedBox.shrink()
                : status == null
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Pomodice needs no permissions on this device.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    children: [
                      for (final p in _permissions)
                        _tile(theme, p, status[p.key] ?? false),
                      const SizedBox(height: 16),
                      Text(
                        'Tap a permission to allow it, or to open the phone\'s '
                        'settings to turn it off again. The last three are '
                        'granted automatically when the app is installed and '
                        'can\'t be turned off.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _tile(ThemeData theme, _Permission p, bool granted) {
    final scheme = theme.colorScheme;
    final canAsk = p.request != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(p.icon),
      title: Text(p.title),
      subtitle: Text(p.why),
      isThreeLine: true,
      trailing: Semantics(
        label: granted ? 'Allowed' : 'Not allowed',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              granted ? Icons.check_circle : Icons.error_outline,
              color: granted ? Colors.green : scheme.error,
              size: 20,
            ),
            const SizedBox(width: 4),
            Text(
              granted ? 'Allowed' : 'Not allowed',
              style: theme.textTheme.labelMedium?.copyWith(
                color: granted ? Colors.green : scheme.error,
              ),
            ),
          ],
        ),
      ),
      // Allowed ones can still be tapped to open the phone's page (e.g. to
      // turn notifications back off); automatic ones have nothing to open.
      onTap: canAsk ? () => _ask(p) : null,
    );
  }
}
