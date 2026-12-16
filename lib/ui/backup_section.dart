// Settings section: save every timer and setting to a file, or restore
// them from one.

import 'package:flutter/material.dart';

import '../app/app.dart';
import '../app/theme/house_theme.dart';
import '../data/backup.dart';
import '../platform/app_blocker.dart' show blockerPlatform;
import '../platform/macros.dart' show macroKindRuns;
import 'layout.dart';

class BackupSection extends StatefulWidget {
  const BackupSection({super.key});

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _backup() => _run(() async {
    final scope = AppScope.of(context);
    final now = DateTime.now();
    final data = BackupData(
      createdAt: now,
      presets: scope.store.presets,
      settings: scope.settings.toBackup(),
      soundFiles: await scope.settings.soundFilesForBackup(),
    );
    try {
      final where = await backupFiles.save(
        fileName: backupFileName(now),
        bytes: data.encode(),
      );
      if (where != null && mounted) _snack('Backup saved to $where');
    } catch (e) {
      if (mounted) _snack('Backup failed: $e');
    }
  });

  Future<void> _restore() => _run(() async {
    final BackupData data;
    try {
      final bytes = await backupFiles.pickJson();
      if (bytes == null) return;
      data = BackupData.parse(bytes);
    } on BackupFormatException catch (e) {
      if (mounted) await _showError(e.message);
      return;
    } catch (e) {
      if (mounted) await _showError('The file could not be read ($e).');
      return;
    }
    if (!mounted || !await _confirmReplace(data)) return;
    if (!mounted) return;
    final scope = AppScope.of(context);
    final current = scope.store.presets;
    // This device's own macros stay, with their links in the same timers.
    final kept = await scope.settings.restoreBackup(
      data.settings,
      files: data.soundFiles,
      keepMacro: (m) => macroKindRuns(m.kind),
    );
    await scope.store.replaceAll(
      keepBlockedApps(
        keepMacroLinks(data.presets, current, kept),
        current,
        blockerPlatform,
      ),
    );
    if (mounted) _snack('Backup restored');
  });

  Future<void> _showError(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Cannot restore this file'),
      content: Text('$message\n\nYour current timers were not changed.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  Future<bool> _confirmReplace(BackupData data) async {
    final d = data.createdAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final when =
        '${d.year}-${two(d.month)}-${two(d.day)}, ${two(d.hour)}:${two(d.minute)}';
    final n = data.presets.length;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('Replace all timers?'),
          content: Text(
            'Backup from $when\n$n ${n == 1 ? 'timer' : 'timers'}\n\n'
            'All current timers and settings will be replaced. This cannot '
            'be undone. Make a backup first if you may need them.\n\n'
            'Macros that only run on this device are kept.',
            key: const Key('restore-summary'),
          ),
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
              child: const Text('Replace all'),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsHeading('Data'),
        const SizedBox(height: 4),
        ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: !_busy,
          leading: const Icon(Icons.save_alt),
          title: const Text('Back up'),
          subtitle: const Text('Saves all timers and settings to a file'),
          onTap: _backup,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: !_busy,
          leading: const Icon(Icons.restore),
          title: const Text('Restore from backup'),
          subtitle: const Text('Replaces all current timers and settings'),
          onTap: _restore,
        ),
        if (!isMobilePlatform)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'There is no sync between devices yet. To move your timers, '
              'back up here and restore the file on the other device.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
