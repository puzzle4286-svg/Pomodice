// Choosing the apps a phase or group blocks while it runs. Apps a group
// around it already blocks are shown ticked and greyed out: they are
// blocked anyway and can only be changed in that group.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/preset.dart';
import '../platform/app_blocker.dart';
import 'home_screen.dart' show contentMaxWidth;

/// An app blocked by a group around the phase or group being edited.
typedef InheritedBlock = ({String group, BlockedApp app});

/// The apps of this device among [apps].
List<BlockedApp> _here(Iterable<BlockedApp> apps) => [
  for (final a in apps)
    if (a.platform == blockerPlatform) a,
];

/// The "Blocked apps" row of the phase and group editors: what this one
/// blocks, and what groups around it block already.
class BlockedAppsTile extends StatelessWidget {
  const BlockedAppsTile({
    super.key,
    required this.selected,
    required this.inherited,
    required this.onChanged,
    this.group = false,
  });

  /// Every device's apps; only this device's are shown and changed.
  final List<BlockedApp> selected;
  final List<InheritedBlock> inherited;
  final ValueChanged<List<BlockedApp>> onChanged;

  /// Editing a group (its phases are blocked) rather than a phase.
  final bool group;

  @override
  Widget build(BuildContext context) {
    final supported = blockerPlatform != null;
    final fromGroups = {
      for (final i in inherited)
        if (i.app.platform == blockerPlatform) i.app,
    };
    final own = [
      for (final a in _here(selected))
        if (!fromGroups.contains(a)) a.name,
    ];
    final elsewhere = selected.where((a) => a.platform != blockerPlatform);
    final lines = <String>[
      if (!supported)
        'Not available on this device'
      else
        own.isEmpty ? 'None' : own.join(', '),
      if (fromGroups.isNotEmpty)
        'From ${_groupNames(inherited)}: '
            '${fromGroups.map((a) => a.name).join(', ')}',
      if (elsewhere.isNotEmpty)
        '${elsewhere.length} more on your '
            '${blockerPlatformName(elsewhere.first.platform)}',
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: supported,
      leading: const Icon(Icons.block),
      title: Text(group ? 'Blocked apps in this group' : 'Blocked apps'),
      subtitle: Text(lines.join('\n')),
      trailing: const Icon(Icons.chevron_right),
      onTap: !supported
          ? null
          : () async {
              final r = await Navigator.of(context).push<List<BlockedApp>>(
                MaterialPageRoute(
                  builder: (_) => BlockedAppsScreen(
                    selected: selected,
                    inherited: inherited,
                    group: group,
                  ),
                ),
              );
              if (r != null) onChanged(r);
            },
    );
  }
}

/// "Pomodoro", or "Pomodoro and Warm-up", of this device's apps.
String _groupNames(List<InheritedBlock> inherited) {
  final names = <String>{
    for (final i in inherited)
      if (i.app.platform == blockerPlatform) i.group,
  }.toList();
  return names.length == 1
      ? names.first
      : '${names.take(names.length - 1).join(', ')} and ${names.last}';
}

/// Picks this device's blocked apps; returns the whole list (other
/// devices' apps kept) on Save.
class BlockedAppsScreen extends StatefulWidget {
  const BlockedAppsScreen({
    super.key,
    required this.selected,
    required this.inherited,
    this.group = false,
  });

  final List<BlockedApp> selected;
  final List<InheritedBlock> inherited;
  final bool group;

  @override
  State<BlockedAppsScreen> createState() => _BlockedAppsScreenState();
}

class _BlockedAppsScreenState extends State<BlockedAppsScreen>
    with WidgetsBindingObserver {
  /// This device's chosen apps, by id, with their names.
  late final Map<String, String> _chosen = {
    for (final a in _here(widget.selected)) a.id: a.name,
  };

  /// Apps groups around it block (this device's), by id: which group.
  late final Map<String, String> _fromGroup = {
    for (final i in widget.inherited.reversed)
      if (i.app.platform == blockerPlatform) i.app.id: i.group,
  };

  /// Names of inherited apps, for those not installed.
  late final Map<String, String> _inheritedNames = {
    for (final i in widget.inherited)
      if (i.app.platform == blockerPlatform) i.app.id: i.app.name,
  };

  List<BlockableApp>? _apps;
  Object? _error;
  BlockerStatus? _status;
  String _query = '';
  bool _showSystem = false;
  bool _settingUp = false;

  /// Ids listed first (chosen or inherited when the page opened), fixed
  /// so rows don't jump while ticking.
  late final Set<String> _first = {..._chosen.keys, ..._fromGroup.keys};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Accessibility settings: show the new state.
    if (state == AppLifecycleState.resumed) _refreshStatus();
  }

  Future<void> _load() async {
    try {
      final apps = await blocker.apps();
      if (mounted) setState(() => _apps = apps);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _refreshStatus() async {
    final s = await blocker.status();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _setUp() async {
    setState(() => _settingUp = true);
    await blocker.setUp();
    await _refreshStatus();
    if (mounted) setState(() => _settingUp = false);
  }

  void _toggle(String id, String name) {
    HapticFeedback.selectionClick();
    setState(
      () => _chosen.containsKey(id) ? _chosen.remove(id) : _chosen[id] = name,
    );
  }

  void _save() {
    final platform = blockerPlatform!;
    Navigator.pop(context, [
      for (final a in widget.selected)
        if (a.platform != platform) a,
      for (final MapEntry(:key, :value) in _chosen.entries)
        BlockedApp(platform: platform, id: key, name: value),
    ]);
  }

  /// Rows: chosen and inherited first (also those not installed), then
  /// the rest by name; system apps only when asked for or chosen.
  List<BlockableApp> _rows(List<BlockableApp> apps) {
    final installed = {for (final a in apps) a.id};
    final missing = [
      for (final id in _first)
        if (!installed.contains(id))
          BlockableApp(id: id, name: _chosen[id] ?? _inheritedNames[id] ?? id),
    ];
    final all = [...missing, ...apps];
    final q = _query;
    bool shown(BlockableApp a) =>
        (_showSystem || !a.system || _first.contains(a.id)) &&
        (q.isEmpty ||
            a.name.toLowerCase().contains(q) ||
            a.id.toLowerCase().contains(q));
    return [
      ...all.where((a) => _first.contains(a.id) && shown(a)),
      ...all.where((a) => !_first.contains(a.id) && shown(a)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final apps = _apps;
    final rows = apps == null ? const <BlockableApp>[] : _rows(apps);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final header = <Widget>[
      if (_status case final s? when !s.ready) _statusCard(theme, s),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Text(
          '${widget.group ? 'While any phase in this group runs' : 'While this phase runs'}, '
          '${blockerPlatform == 'android' ? 'opening a blocked app closes it' : 'blocked apps are minimized'}.'
          '${_fromGroup.isEmpty ? '' : ' Greyed out apps are blocked by a group around it; change them there.'}',
          style: muted,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: TextField(
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Search apps',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.group ? 'Blocked apps in this group' : 'Blocked apps',
        ),
        actions: [
          IconButton(
            tooltip: _showSystem ? 'Hide system apps' : 'Show system apps',
            isSelected: _showSystem,
            onPressed: () => setState(() => _showSystem = !_showSystem),
            icon: const Icon(Icons.settings_applications_outlined),
            selectedIcon: const Icon(Icons.settings_applications),
          ),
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
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 32),
              itemCount:
                  header.length +
                  (apps == null || rows.isEmpty ? 1 : rows.length),
              itemBuilder: (context, i) {
                if (i < header.length) return header[i];
                if (apps == null) {
                  return Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : Text(
                              'Could not list the apps: $_error',
                              textAlign: TextAlign.center,
                              style: muted,
                            ),
                    ),
                  );
                }
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No apps match.',
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  );
                }
                return _row(theme, rows[i - header.length], apps);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(ThemeData theme, BlockableApp a, List<BlockableApp> apps) {
    final group = _fromGroup[a.id];
    final installed = apps.any((x) => x.id == a.id);
    final notes = [
      if (group != null) 'Blocked by $group',
      if (!installed) 'Not installed',
      if (a.system && group == null && installed) 'System app',
    ];
    return CheckboxListTile(
      key: ValueKey(a.id),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      secondary: _icon(a),
      title: Text(a.name),
      subtitle: notes.isEmpty ? null : Text(notes.join(' · ')),
      value: group != null || _chosen.containsKey(a.id),
      // Blocked by a group around it: shown, not changeable here.
      onChanged: group != null ? null : (_) => _toggle(a.id, a.name),
    );
  }

  Widget _icon(BlockableApp a) {
    const fallback = SizedBox(
      width: 40,
      height: 40,
      child: Icon(Icons.apps, size: 32),
    );
    final bytes = a.icon;
    if (bytes == null) return fallback;
    return Image.memory(
      bytes,
      width: 40,
      height: 40,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _statusCard(ThemeData theme, BlockerStatus s) {
    final scheme = theme.colorScheme;
    final action = s.action;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: scheme.onErrorContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    s.message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _settingUp ? null : _setUp,
                  child: Text(action),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
