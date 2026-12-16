// The list of phases and groups, shared by the timer editor and the group
// editor. A group opens its own page with the same list, so groups can
// hold groups as deep as needed while each page stays one flat list.

import 'package:flutter/material.dart';
import 'curfinity.dart';
import 'package:flutter/services.dart';

import '../app/theme/house_theme.dart';
import '../models/dice.dart';
import '../models/preset.dart';
import '../util/format.dart';
import 'home_screen.dart' show contentMaxWidth, phaseIcon;
import 'blocked_apps_screen.dart';
import 'layout.dart';
import 'phase_sheet.dart';
import 'swipe_actions.dart';

/// "Group", or the group's name.
String groupName(PhaseGroup g) => g.label.isEmpty ? 'Group' : g.label;

/// "4 rounds · 2 phases", or "Endless · 2 phases".
String groupSummary(PhaseGroup g) {
  final n = g.phaseCount;
  final rounds = switch (g.repeat) {
    0 => 'Endless',
    1 => '1 round',
    final r => '$r rounds',
  };
  return '$rounds · ${n == 1 ? '1 phase' : '$n phases'}';
}

/// "Repeats its phases endlessly", "Runs its phases once", "… 3 times";
/// a group adds that it then moves on.
String roundsText(int rounds, {bool group = false}) => switch (rounds) {
  0 => 'Repeats its phases endlessly',
  1 => 'Runs its phases once${group ? ', then moves on' : ''}',
  final n => 'Runs its phases $n times${group ? ', then moves on' : ''}',
};

/// Curfinity when endless, a repeat arrow for a count, a plain arrow for once.
IconData roundsIcon(int rounds) => switch (rounds) {
  0 => curfinityIcon,
  1 => Icons.arrow_right_alt,
  _ => Icons.repeat,
};

/// "Pomodoro is set to run endless." in red italics with the name in
/// bold, one line per endless group, under
/// a timer's or group's rounds; nothing when there are none.
Widget endlessHint(BuildContext context, List<String> names) {
  if (names.isEmpty) return const SizedBox.shrink();
  final theme = Theme.of(context);
  final color = theme.colorScheme.error;
  final style = theme.textTheme.bodySmall?.copyWith(
    color: color,
    fontStyle: FontStyle.italic,
  );
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final n in names)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(curfinityIcon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: n,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const TextSpan(text: ' is set to run endless.'),
                      ],
                    ),
                    style: style,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// A whole number with − and + buttons, e.g. a group's rounds.
class CountStepper extends StatelessWidget {
  const CountStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 99,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    void set(int v) {
      HapticFeedback.selectionClick();
      onChanged(v);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          tooltip: 'Fewer',
          onPressed: value > min ? () => set(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton.outlined(
          tooltip: 'More',
          onPressed: value < max ? () => set(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// "Rounds" with a stepper, as one settings row.
Widget roundsRow(
  BuildContext context, {
  required int value,
  required String subtitle,
  required ValueChanged<int> onChanged,
  int min = 1,
}) => ListTile(
  contentPadding: EdgeInsets.zero,
  title: const Text('Rounds'),
  subtitle: Text(subtitle),
  trailing: CountStepper(value: value, min: min, onChanged: onChanged),
);

Future<bool> confirmDiscardDialog(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Discard changes?'),
      content: Text('Your changes to this $what will be lost.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Editing a list of steps: rows, adding, editing, reordering, swiping.
/// A group's row opens with its arrow to show what it holds (to any
/// depth); tapping anything inside edits it in place.
mixin StepListEditing<T extends StatefulWidget> on State<T> {
  List<TimerStep> get steps;
  Color get stepColor;

  /// Records a change (and marks the page as changed).
  void touch(VoidCallback f);

  /// Whether nothing runs before this list's first step, so a leading
  /// Multiply has nothing to multiply.
  bool get startsTimer;

  /// Whether a phase may not be removed when it is the only one left
  /// (the timer); a group may end up empty.
  bool get keepsOnePhase;

  /// Ranges of the steps in this list, in their timer.
  Map<TimerStep, Range> get stepRanges;

  /// Text under a leading Multiply that has nothing before it.
  String get orphanNote => 'needs a phase before it';

  /// Names of the endless groups elsewhere in the timer (outside this
  /// list); a group's editor gets them from the page that opened it.
  List<String> get endlessOutside => const [];

  /// This page's own group's name when it is endless.
  String? get endlessSelf => null;

  /// Apps blocked by the groups around this list (this page's own group
  /// included): every step in it is blocked from them too.
  List<InheritedBlock> get blockedOutside => const [];

  /// Apps blocked around the step at [path] (null: a new step at the
  /// end of this list): this list's, plus those of the groups in this
  /// list that hold it.
  List<InheritedBlock> _blockedAround(List<int>? path) {
    final out = [...blockedOutside];
    if (path == null) return out;
    var list = steps;
    for (final i in path.take(path.length - 1)) {
      final g = list[i] as PhaseGroup;
      out.addAll([
        for (final a in g.blockedApps) (group: groupName(g), app: a),
      ]);
      list = g.steps;
    }
    return out;
  }

  /// The endless groups in [list] and inside its groups, leaving out
  /// [skip] and everything in it.
  static List<String> _endlessIn(List<TimerStep> list, [TimerStep? skip]) => [
    for (final s in list)
      if (s is PhaseGroup && !identical(s, skip)) ...[
        if (s.repeat == 0) groupName(s),
        ..._endlessIn(s.steps, skip),
      ],
  ];

  /// The endless groups in the timer other than this page's own, for
  /// [endlessHint].
  List<String> get endlessOthers => [...endlessOutside, ..._endlessIn(steps)];

  /// Open groups, by their path ("0/2": the third step of the first).
  final Set<String> _open = {};

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static const _lastPhase =
      'A timer needs at least one phase. Add another before deleting this one.';

  /// Drops the keyboard first, so a name field doesn't take focus (and
  /// the keyboard) back when the page returns.
  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  int get _phaseTotal => steps.fold(0, (n, s) => n + s.phaseCount);

  TimerStep _at(List<int> path) {
    TimerStep s = steps[path.first];
    for (final i in path.skip(1)) {
      s = (s as PhaseGroup).steps[i];
    }
    return s;
  }

  /// [g] with the step at [rest] replaced by [v], or removed when null.
  static PhaseGroup _replaced(PhaseGroup g, List<int> rest, TimerStep? v) {
    final list = [...g.steps];
    if (rest.length == 1) {
      v == null ? list.removeAt(rest.first) : list[rest.first] = v;
    } else {
      list[rest.first] = _replaced(
        list[rest.first] as PhaseGroup,
        rest.sublist(1),
        v,
      );
    }
    return g.copyWith(steps: list);
  }

  /// Puts [v] at [path] (null removes it), or adds it when [path] is null.
  /// Refuses to remove the timer's last phase.
  void _apply(List<int>? path, TimerStep? v) {
    if (path == null) {
      if (v != null) touch(() => steps.add(v));
      return;
    }
    if (v == null && keepsOnePhase && _phaseTotal - _at(path).phaseCount == 0) {
      return _notice(_lastPhase);
    }
    touch(() {
      if (path.length == 1) {
        v == null ? steps.removeAt(path.first) : steps[path.first] = v;
      } else {
        steps[path.first] = _replaced(
          steps[path.first] as PhaseGroup,
          path.sublist(1),
          v,
        );
      }
      // Paths after a removed step move up; start those closed.
      if (v == null) _open.clear();
    });
  }

  /// Whether nothing runs before the step at [path].
  bool _first(List<int> path) => startsTimer && path.every((i) => i == 0);

  Future<void> editPhase(List<int>? path) async {
    _unfocus();
    final r = await showPhaseEditor(
      context,
      initial: path == null ? null : _at(path) as Phase,
      color: stepColor,
      hasPrevious: path == null
          ? !startsTimer || steps.isNotEmpty
          : !_first(path),
      inheritedBlocks: _blockedAround(path),
    );
    if (r == null) return;
    if (r.delete) {
      if (path != null) _apply(path, null);
    } else if (r.phase case final p?) {
      _apply(path, p);
    }
  }

  Future<void> editGroup(List<int>? path) async {
    _unfocus();
    final r = await Navigator.of(context).push<GroupResult>(
      MaterialPageRoute(
        builder: (_) => GroupEditorScreen(
          initial: path == null ? null : _at(path) as PhaseGroup,
          color: stepColor,
          endlessOutside: [
            ...endlessOutside,
            ?endlessSelf,
            ..._endlessIn(steps, path == null ? null : _at(path)),
          ],
          startsTimer: path == null
              ? startsTimer && steps.isEmpty
              : _first(path),
          inheritedBlocks: _blockedAround(path),
        ),
      ),
    );
    if (r == null) return;
    if (r.delete) {
      if (path != null) _apply(path, null);
    } else if (r.group case final g?) {
      _apply(path, g);
    }
  }

  void _edit(List<int> path) =>
      _at(path) is PhaseGroup ? editGroup(path) : editPhase(path);

  /// Add group (small) and Add phase, for the floating button spot.
  Widget addButtons() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      FloatingActionButton.small(
        heroTag: null,
        tooltip: 'Add group',
        onPressed: () => editGroup(null),
        child: const Icon(Icons.playlist_add),
      ),
      const SizedBox(width: 12),
      // Icon only where the label wouldn't fit beside the group button.
      if (MediaQuery.sizeOf(context).width < 320)
        FloatingActionButton(
          heroTag: null,
          tooltip: 'Add phase',
          onPressed: () => editPhase(null),
          child: const Icon(Icons.add),
        )
      else
        FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => editPhase(null),
          icon: const Icon(Icons.add),
          label: const Text('Add phase'),
        ),
    ],
  );

  Widget stepList(EdgeInsets padding, Widget header, {Widget? footer}) =>
      ReorderableListView.builder(
        buildDefaultDragHandles: false,
        padding: padding,
        header: header,
        footer: footer,
        itemCount: steps.length,
        onReorderItem: (a, b) => touch(() {
          steps.insert(b, steps.removeAt(a));
          _open.clear();
        }),
        itemBuilder: _row,
      );

  /// Icon, title and detail line of a step.
  (IconData, String, String, bool orphan) _describe(
    TimerStep s,
    List<int> path,
  ) {
    final r = stepRanges[s] ?? (low: 0, high: 0);
    final orphan = s is MultiplyPhase && _first(path);
    return switch (s) {
      PhaseGroup() => (
        roundsIcon(s.repeat == 1 ? 2 : s.repeat),
        groupName(s),
        '${groupSummary(s)} · ${formatRange(r.low, r.high)}'
            '${s.repeat == 0 ? ' each' : ''}',
        false,
      ),
      final Phase p => (
        phaseIcon(p.kind),
        p.label.isEmpty ? '${phaseKindLabel(p.kind)} phase' : p.label,
        orphan
            ? '${phaseSummary(p)} · $orphanNote'
            : '${phaseSummary(p)} · ${formatRange(r.low, r.high)}',
        orphan,
      ),
    };
  }

  /// The arrow that opens or closes a group's contents.
  Widget _toggle(String key, PhaseGroup g) {
    final open = _open.contains(key);
    return IconButton(
      tooltip: open ? 'Hide ${groupName(g)}' : 'Show ${groupName(g)}',
      onPressed: () =>
          setState(() => open ? _open.remove(key) : _open.add(key)),
      icon: AnimatedRotation(
        turns: open ? 0.25 : 0,
        duration: const Duration(milliseconds: 150),
        child: const Icon(Icons.chevron_right),
      ),
    );
  }

  /// A group's contents under its row: smaller rows on an indented line
  /// in the timer's colour. Groups inside open the same way.
  Widget _contents(PhaseGroup g, List<int> path) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: stepColor.withValues(alpha: 0.5), width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (g.steps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Empty',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (var i = 0; i < g.steps.length; i++)
            _inner(g.steps[i], [...path, i]),
        ],
      ),
    );
  }

  Widget _inner(TimerStep s, List<int> path) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final key = path.join('/');
    final (icon, title, detail, orphan) = _describe(s, path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => _edit(path),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.fromLTRB(10, 4, 0, 4),
                decoration: BoxDecoration(
                  color: stepColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            detail,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: orphan
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (s is PhaseGroup)
                      _toggle(key, s)
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (s is PhaseGroup && _open.contains(key)) _contents(s, path),
      ],
    );
  }

  Widget _row(BuildContext context, int i) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = steps[i];
    final path = [i];
    final (icon, title, detail, orphan) = _describe(s, path);
    final what = s is PhaseGroup ? 'group' : 'phase';
    final open = s is PhaseGroup && _open.contains('$i');
    return SwipeActions(
      key: ObjectKey(s),
      onEdit: () => _edit(path),
      margin: const EdgeInsets.only(bottom: 6),
      radius: 4,
      onDuplicate: () => touch(() {
        steps.insert(i + 1, TimerStep.fromJson(s.toJson()));
        _open.clear();
      }),
      confirmDelete: () async {
        if (keepsOnePhase && _phaseTotal - s.phaseCount == 0) {
          _notice(_lastPhase);
          return false;
        }
        return confirmDeleteDialog(
          context,
          title: s.label.isEmpty ? 'Delete this $what?' : 'Delete ${s.label}?',
          message: s is PhaseGroup
              ? 'The group and its phases will be removed.'
              : 'The phase will be removed.',
        );
      },
      onDelete: () => touch(() {
        steps.removeAt(i);
        _open.clear();
      }),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _edit(path),
                onLongPress: () => _edit(path),
                child: EntryStrip(
                  color: stepColor,
                  padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
                  child: Row(
                    children: [
                      Icon(icon, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              detail,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: orphan
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (s is PhaseGroup) _toggle('$i', s),
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            Icons.drag_indicator,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (open) _contents(s, path),
          ],
        ),
      ),
    );
  }
}

typedef GroupResult = ({PhaseGroup? group, bool delete});

/// A group on its own page: name, rounds and its steps.
class GroupEditorScreen extends StatefulWidget {
  const GroupEditorScreen({
    super.key,
    this.initial,
    required this.color,
    required this.startsTimer,
    this.endlessOutside = const [],
    this.inheritedBlocks = const [],
  });

  final PhaseGroup? initial;

  /// Apps the groups around this one block.
  final List<InheritedBlock> inheritedBlocks;

  /// Names of the endless groups elsewhere in the timer.
  final List<String> endlessOutside;
  final Color color;
  final bool startsTimer;

  @override
  State<GroupEditorScreen> createState() => _GroupEditorScreenState();
}

class _GroupEditorScreenState extends State<GroupEditorScreen>
    with StepListEditing {
  late final _name = TextEditingController(text: widget.initial?.label ?? '');
  late int _repeat = widget.initial?.repeat ?? 2;
  late final List<TimerStep> _steps = [...?widget.initial?.steps];
  late List<BlockedApp> _blockedApps = [...?widget.initial?.blockedApps];
  bool _dirty = false;

  @override
  List<TimerStep> get steps => _steps;
  @override
  Color get stepColor => widget.color;
  @override
  bool get startsTimer => widget.startsTimer;
  @override
  bool get keepsOnePhase => false;
  @override
  List<String> get endlessOutside => widget.endlessOutside;
  @override
  String? get endlessSelf =>
      _repeat == 0 ? groupName(PhaseGroup(label: _name.text.trim())) : null;
  @override
  List<InheritedBlock> get blockedOutside => [
    ...widget.inheritedBlocks,
    for (final a in _blockedApps)
      (group: groupName(PhaseGroup(label: _name.text.trim())), app: a),
  ];

  PhaseGroup _group() => PhaseGroup(
    label: _name.text.trim(),
    repeat: _repeat,
    steps: [..._steps],
    blockedApps: _blockedApps,
  );

  // On its own: a leading Multiply in a later round uses this group's
  // last phase, as it does when the timer runs.
  @override
  Map<TimerStep, Range> get stepRanges => presetRanges(
    Preset(id: '', name: '', repeat: 1, steps: [_group()]),
  ).steps;

  @override
  void touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
  });

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_steps.every((s) => s.phaseCount == 0)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Add at least one phase.')),
        );
      return;
    }
    Navigator.pop(context, (group: _group(), delete: false));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final g = _group();
    final total = presetRanges(Preset(id: '', name: '', repeat: 1, steps: [g]));
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          autofocus: widget.initial == null,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name (optional)',
            hintText: 'e.g. Pomodoro',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _dirty = true,
        ),
        roundsRow(
          context,
          value: _repeat,
          min: 0,
          subtitle: roundsText(_repeat, group: true),
          onChanged: (v) => touch(() => _repeat = v),
        ),
        if (_repeat == 0)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'With 0 rounds this group is endless. The timer never '
                  'gets past it, so phases and groups after it won\'t be '
                  'reached.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ),
            ],
          ),
        endlessHint(context, endlessOthers),
        BlockedAppsTile(
          group: true,
          selected: _blockedApps,
          inherited: widget.inheritedBlocks,
          onChanged: (v) => touch(() => _blockedApps = v),
        ),
      ],
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          'Phases',
          style: theme.textTheme.titleMedium?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _steps.isEmpty
              ? 'Add a phase or a group.'
              : total.endless
              ? 'Each round: ${formatRange(total.low, total.high)}'
              : 'All rounds: ${formatRange(total.low, total.high)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
    final delete = widget.initial == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 24),
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () async {
                final nav = Navigator.of(context);
                final ok = await confirmDeleteDialog(
                  context,
                  title: 'Delete ${groupName(widget.initial!)}?',
                  message: 'The group and its phases will be removed.',
                );
                if (ok) nav.pop((group: null, delete: true));
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete group'),
            ),
          );
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await confirmDiscardDialog(context, 'group')) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.initial == null ? 'New group' : 'Edit group'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(onPressed: _save, child: const Text('Save')),
            ),
          ],
        ),
        floatingActionButton: addButtons(),
        body: SafeArea(
          child: isWide(context)
              ? WideColumns(
                  left: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 0, 32),
                    children: [details, ?delete],
                  ),
                  right: stepList(
                    const EdgeInsets.fromLTRB(0, 8, 16, 96),
                    heading,
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: contentMaxWidth,
                    ),
                    child: stepList(
                      const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [details, heading],
                      ),
                      footer: delete,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
