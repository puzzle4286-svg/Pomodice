// Settings → Macros: the list page, the macro editor, the log, the guide
// (with MacroDroid setup) and the picker phases choose theirs with.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../models/macro.dart';
import '../platform/curbox.dart';
import '../platform/macros.dart';
import '../util/format.dart';
import '../app/settings.dart';
import 'home_screen.dart' show contentMaxWidth;

/// Settings → Macros: every macro, to add, edit or delete. Phases pick
/// theirs in their editor.
class MacrosScreen extends StatelessWidget {
  const MacrosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        // Other devices' macros (from a backup) stay hidden but are kept.
        final macros = [
          for (final m in s.macros)
            if (macroKindRuns(m.kind)) m,
        ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Macros'),
            actions: [
              IconButton(
                tooltip: 'Macro log',
                icon: const Icon(Icons.history),
                onPressed: () => openMacroLog(context),
              ),
              IconButton(
                tooltip: 'About macros',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showMacroInfo(context),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => editMacro(context, null),
            icon: const Icon(Icons.add),
            label: const Text('Add macro'),
          ),
          body: SafeArea(
            child: macros.isEmpty
                ? _emptyNote(
                    context,
                    'No macros yet. Macros can fire once at the start or end '
                    'of a phase.',
                  )
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: contentMaxWidth,
                      ),
                      child: ListView(
                        // Room under the last row for the Add button.
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                            child: Text(
                              'Macros can fire once at the start or end of a phase.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          for (final m in macros)
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: Icon(macroIcon(m)),
                              title: Text(m.displayName),
                              subtitle: Text(
                                [m.summary, ?macroElsewhere(m)].join(' · '),
                              ),
                              trailing: const Icon(Icons.edit_outlined),
                              onTap: () => editMacro(context, m),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

/// Opens the macro editor page: adds a macro ([macro] null) or edits or
/// deletes one. Returns the saved macro, or null when closed or deleted.
Future<Macro?> editMacro(BuildContext context, Macro? macro) async {
  final s = AppScope.of(context).settings;
  final r = await Navigator.of(context).push<({Macro? macro, bool delete})>(
    MaterialPageRoute(builder: (_) => _MacroEditor(initial: macro)),
  );
  if (r == null) return null;
  if (r.delete) {
    if (macro != null) s.deleteMacro(macro.id);
    return null;
  }
  final m = r.macro;
  if (m == null) return null;
  macro == null ? s.addMacro(m) : s.updateMacro(m);
  return m;
}

IconData macroKindIcon(MacroKind k) => switch (k) {
  MacroKind.broadcast => Icons.bolt_outlined,
  MacroKind.curbox => Icons.shield_outlined,
  MacroKind.command => Icons.terminal,
};

IconData curboxActionIcon(CurboxAction a) => switch (a) {
  CurboxAction.focus => Icons.do_not_disturb_on_outlined,
  CurboxAction.appBlocker => Icons.block,
  CurboxAction.grayscale => Icons.contrast,
  CurboxAction.keywordGroup => Icons.label_outline,
  CurboxAction.keywordBlocker => Icons.spellcheck,
  CurboxAction.reelBlocker => Icons.video_library_outlined,
  CurboxAction.reelCounter => Icons.numbers,
  CurboxAction.uiHider => Icons.visibility_off_outlined,
  CurboxAction.dnd => Icons.notifications_off_outlined,
};

/// A macro's icon in lists: its Curbox action, or its kind.
IconData macroIcon(Macro m) => m.kind == MacroKind.curbox
    ? curboxActionIcon(m.curboxAction)
    : macroKindIcon(m.kind);

String _kindDescription(MacroKind k) => switch (k) {
  MacroKind.broadcast =>
    'MacroDroid, Tasker, Easer or any app that reacts to a broadcast',
  MacroKind.curbox =>
    'Focus sessions, blockers, grayscale and more, through Curbox\'s API',
  MacroKind.command => 'Runs a shell command on this computer',
};

/// "phone only" or "computer only" for a macro that doesn't run here.
String? macroElsewhere(Macro m) => macroKindRuns(m.kind)
    ? null
    : m.kind == MacroKind.command
    ? 'computer only'
    : 'phone only';

/// The whole macro on one page: its type, then that type's settings and
/// a label. Adding starts with only the type menu; editing opens with
/// everything filled in.
class _MacroEditor extends StatefulWidget {
  const _MacroEditor({this.initial});

  final Macro? initial;

  @override
  State<_MacroEditor> createState() => _MacroEditorState();
}

class _MacroEditorState extends State<_MacroEditor> {
  late final _label = TextEditingController(text: widget.initial?.name ?? '');
  late final _macroName = TextEditingController(
    text: widget.initial?.macroName ?? '',
  );
  late final _command = TextEditingController(
    text: widget.initial?.command ?? '',
  );

  /// Null until chosen.
  late MacroKind? _kind = widget.initial?.kind;
  late CurboxAction? _action = widget.initial?.kind == MacroKind.curbox
      ? widget.initial!.curboxAction
      : null;
  late String _group = widget.initial?.curboxGroup ?? '';
  late String _groupName = widget.initial?.curboxGroupName ?? '';
  late bool _enable = widget.initial?.curboxEnable ?? true;

  /// Tests sent from this page, shown under the button.
  int _tests = 0;
  String? _testAnswer;

  /// Curbox's state, and the groups of the chosen action's kind.
  CurboxStatus? _curbox;
  List<CurboxGroup>? _groups;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (_kind == MacroKind.curbox) _loadCurbox();
  }

  @override
  void dispose() {
    _label.dispose();
    _macroName.dispose();
    _command.dispose();
    super.dispose();
  }

  void _resetTest() {
    _tests = 0;
    _testAnswer = null;
  }

  void _chooseKind(MacroKind? k) {
    if (k == null || k == _kind) return;
    setState(() {
      _kind = k;
      _resetTest();
    });
    if (k == MacroKind.curbox && _curbox == null) _loadCurbox();
  }

  void _chooseAction(CurboxAction? a) {
    if (a == null || a == _action) return;
    setState(() {
      _action = a;
      _group = '';
      _groupName = '';
      _groups = null;
      _enable = true;
      _resetTest();
    });
    if (a.needsTarget) _loadCurbox();
  }

  Future<void> _loadCurbox() async {
    setState(() => _loading = true);
    final status = await curboxStatus();
    final kind = _action?.listKind;
    final groups = status.granted && kind != null
        ? await curboxGroups(kind: kind)
        : null;
    if (!mounted || _action?.listKind != kind) return;
    setState(() {
      _loading = false;
      _curbox = status;
      _groups = groups;
      // One group: pick it. A known one: refresh its name.
      if (groups != null) {
        if (_group.isEmpty && groups.length == 1) {
          _group = groups.first.id;
          _groupName = groups.first.name;
        }
        for (final g in groups) {
          if (g.id == _group) _groupName = g.name;
        }
      }
    });
  }

  Future<void> _allowCurbox() async {
    await requestCurboxAccess();
    await _loadCurbox();
  }

  Macro _macro() {
    final curbox = _kind == MacroKind.curbox;
    final a = _action ?? CurboxAction.focus;
    return Macro(
      id: widget.initial?.id ?? Macro.newId(),
      name: _label.text.trim(),
      kind: _kind ?? MacroKind.broadcast,
      macroName: _kind == MacroKind.broadcast ? _macroName.text.trim() : '',
      command: _kind == MacroKind.command ? _command.text.trim() : '',
      curboxAction: a,
      curboxGroup: curbox && a.needsTarget ? _group : '',
      curboxGroupName: curbox && a.needsTarget ? _groupName : '',
      curboxEnable: !curbox || !a.isSwitch || _enable,
    );
  }

  bool get _valid => switch (_kind) {
    null => false,
    MacroKind.broadcast => _macroName.text.trim().isNotEmpty,
    MacroKind.curbox =>
      _action != null && (!_action!.needsTarget || _group.isNotEmpty),
    MacroKind.command => _command.text.trim().isNotEmpty,
  };

  void _save() {
    if (!_valid) return;
    Navigator.pop(context, (macro: _macro(), delete: false));
  }

  Future<void> _test() async {
    final m = _macro();
    final settings = AppScope.of(context).settings;
    void log(String what, String answer) => settings.logMacro(
      MacroLogEntry(
        at: DateTime.now(),
        macro: m.displayName,
        what: what,
        answer: answer,
        phase: 'Test',
      ),
    );
    String? answer;
    if (m.kind == MacroKind.command) {
      answer = await fireMacro(
        MacroEvent(
          macro: m,
          event: 'start',
          phase: 'Test',
          timer: 'Pomodice',
          next: 'Break',
          phaseNumber: 1,
          seconds: 60,
        ),
      );
      log('Command', answer);
    } else if (m.kind == MacroKind.broadcast) {
      final sent = await fireMacro(
        MacroEvent(
          macro: m,
          event: 'start',
          phase: 'Test',
          timer: 'Pomodice',
          next: 'Break',
          phaseNumber: 1,
          seconds: 60,
        ),
      );
      log('Broadcast "${m.macroName}"', sent);
    } else if (m.curboxAction == CurboxAction.focus) {
      answer = await startCurboxFocus(
        m.curboxGroup,
        DateTime.now().add(const Duration(minutes: 1)),
      );
      log('Focus on with ${m.curboxGroupName} for 1 minute', answer);
    } else {
      // Switch it for 10 seconds, then put it back.
      final r = await setCurboxSwitch(
        m.curboxAction,
        target: m.curboxGroup,
        enable: m.curboxEnable,
      );
      answer = r.answer;
      final was = r.was == null ? '' : ' (was ${r.was! ? 'on' : 'off'})';
      log('${m.curboxSwitchName(m.curboxEnable)} for 10 seconds$was', r.answer);
      if (r.answer == 'OK') {
        final back = r.was ?? !m.curboxEnable;
        if (back != m.curboxEnable) {
          Future.delayed(const Duration(seconds: 10), () async {
            final r = await setCurboxSwitch(
              m.curboxAction,
              target: m.curboxGroup,
              enable: back,
            );
            log('Put back: ${m.curboxSwitchName(back)}', r.answer);
          });
        }
      }
    }
    if (mounted) {
      setState(() {
        _tests++;
        _testAnswer = answer;
      });
    }
  }

  /// A menu row: title with a line under it.
  DropdownMenuEntry<T> _entry<T>(
    T value,
    String title,
    String description,
    IconData icon,
    TextStyle? muted,
  ) => DropdownMenuEntry(
    value: value,
    label: title,
    leadingIcon: Icon(icon),
    labelWidget: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          Text(description, style: muted),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final kind = _kind;
    final action = _action;
    final curbox = kind == MacroKind.curbox;
    // Everything but the menus waits until the macro's type (and, for
    // Curbox, its action) is chosen.
    final ready =
        kind == MacroKind.broadcast ||
        kind == MacroKind.command ||
        (curbox && action != null);
    // Tests only where this kind of macro runs.
    final runs = kind != null && macroKindRuns(kind);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initial == null ? 'Add macro' : 'Edit macro'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _valid ? _save : null,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                DropdownMenu<MacroKind>(
                  expandedInsets: EdgeInsets.zero,
                  requestFocusOnTap: false,
                  label: kind == null ? null : const Text('Macro type'),
                  hintText: 'Choose macro type',
                  initialSelection: kind,
                  leadingIcon: kind == null ? null : Icon(macroKindIcon(kind)),
                  dropdownMenuEntries: [
                    // What runs here, and the macro's own type if not.
                    for (final k in MacroKind.values)
                      if (macroKindRuns(k) || k == widget.initial?.kind)
                        _entry(
                          k,
                          k.label,
                          _kindDescription(k),
                          macroKindIcon(k),
                          muted,
                        ),
                  ],
                  onSelected: _chooseKind,
                ),
                if (kind == MacroKind.command) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _command,
                    minLines: 1,
                    maxLines: 4,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(
                      labelText: 'Command',
                      hintText: 'e.g. notify-send "\$POMODICE_PHASE"',
                      helperText:
                          'Runs with sh. About Macros lists the variables '
                          'it gets.',
                      helperMaxLines: 2,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (kind == MacroKind.broadcast) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _macroName,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: 'Macro name',
                      hintText: 'e.g. Signal note',
                      helperText:
                          'Sent as the "macro" extra; your automation app '
                          'matches on it.',
                      helperMaxLines: 2,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (curbox) ...[
                  const SizedBox(height: 16),
                  DropdownMenu<CurboxAction>(
                    expandedInsets: EdgeInsets.zero,
                    requestFocusOnTap: false,
                    label: action == null ? null : const Text('Curbox action'),
                    hintText: 'Choose what Curbox does',
                    initialSelection: action,
                    leadingIcon: action == null
                        ? null
                        : Icon(curboxActionIcon(action)),
                    menuHeight: 480,
                    dropdownMenuEntries: [
                      for (final a in CurboxAction.values)
                        _entry(
                          a,
                          a.label,
                          a.description,
                          curboxActionIcon(a),
                          muted,
                        ),
                    ],
                    onSelected: _chooseAction,
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 16),
                    ..._curboxPart(action, muted),
                  ],
                ],
                if (ready) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _label,
                    maxLength: 40,
                    decoration: InputDecoration(
                      labelText: 'Label (optional)',
                      hintText: _macro().copyWith(name: '').displayName,
                      helperText:
                          'Empty: '
                          '"${_macro().copyWith(name: '').displayName}".',
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
                  if (curbox) ...[
                    const SizedBox(height: 8),
                    Text(_curboxExplanation(action!), style: muted),
                  ],
                ],
                // Test on the left, Delete on the right.
                if ((ready && runs) || widget.initial != null) ...[
                  const SizedBox(height: 16),
                  // Side by side; the delete button drops below when
                  // there isn't room.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (ready && runs)
                        TextButton.icon(
                          icon: const Icon(Icons.play_arrow_outlined),
                          label: Text(switch (action) {
                            _ when kind == MacroKind.command => 'Run a test',
                            _ when !curbox => 'Send a test',
                            CurboxAction.focus => 'Test: 1 minute of focus',
                            _ => 'Test: switch it for 10 seconds',
                          }),
                          onPressed: _valid ? _test : null,
                        ),
                      if (widget.initial != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.error,
                          ),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete macro'),
                          onPressed: () => Navigator.pop(context, (
                            macro: null,
                            delete: true,
                          )),
                        ),
                    ],
                  ),
                  if (ready && runs && _tests > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        _testResult(kind, action),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color:
                              kind != MacroKind.broadcast &&
                                  !const {
                                    'OK',
                                    'Done',
                                    'Running',
                                  }.contains(_testAnswer)
                              ? scheme.error
                              : scheme.primary,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _curboxExplanation(CurboxAction action) {
    if (action == CurboxAction.focus) {
      return 'Picked for a phase\'s start, focus is on during the phase: '
          'off again when it ends, is skipped or the timer stops.';
    }
    return 'Picked for a phase\'s start, it lasts for the phase: put back '
        'as it was when the phase ends, is skipped or the timer stops. '
        'Picked for its end, the change stays. Curbox\'s settings delay can '
        'hold back a change that loosens a restriction.';
  }

  String _testResult(MacroKind kind, CurboxAction? action) {
    if (kind == MacroKind.command) {
      return switch (_testAnswer ?? '') {
        'Done' => 'Done: the command finished without errors.',
        'Running' => 'Still running after 10 seconds; it is left to finish.',
        final a => a,
      };
    }
    if (kind == MacroKind.broadcast) {
      return 'Sent${_tests > 1 ? ' ($_tests×)' : ''}: the start of a phase '
          'called "Test".';
    }
    final answer = _testAnswer ?? 'nothing';
    if (answer != 'OK') return 'Curbox answered $answer.';
    if (action == CurboxAction.focus) return 'Curbox focus is on for 1 minute.';
    return '${_enable ? 'On' : 'Off'} for 10 seconds, then back as it was.';
  }

  /// Curbox's state (install it, allow Pomodice), then the group and the
  /// on/off choice when the action has them.
  List<Widget> _curboxPart(CurboxAction action, TextStyle? muted) {
    final status = _curbox;
    if (_loading && status == null) {
      return const [LinearProgressIndicator()];
    }
    if (status == null || !status.installed) {
      return [
        Text(
          'Curbox isn\'t installed. Get it from F-Droid or curbox.app.',
          style: muted,
        ),
      ];
    }
    if (!status.granted) {
      return [
        Text(
          'Curbox needs to allow Pomodice first. It asks you on its own '
          'screen. You can take it back in Curbox, under Reducers, '
          'Curbox API.',
          style: muted,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            icon: const Icon(Icons.link),
            label: const Text('Allow in Curbox'),
            onPressed: _loading ? null : _allowCurbox,
          ),
        ),
      ];
    }
    return [
      if (action.needsTarget) ..._groupPart(action, muted),
      if (action.needsTarget && action.isSwitch) const SizedBox(height: 16),
      if (action.isSwitch)
        DropdownMenu<bool>(
          expandedInsets: EdgeInsets.zero,
          requestFocusOnTap: false,
          label: const Text('During the phase'),
          initialSelection: _enable,
          dropdownMenuEntries: const [
            DropdownMenuEntry(value: true, label: 'Turn on'),
            DropdownMenuEntry(value: false, label: 'Turn off'),
          ],
          onSelected: (v) => setState(() {
            _enable = v ?? true;
            _resetTest();
          }),
        ),
      if (action == CurboxAction.focus && status.version < 4)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Update Curbox for exact end times; this version rounds to whole '
            'minutes.',
            style: muted,
          ),
        ),
    ];
  }

  List<Widget> _groupPart(CurboxAction action, TextStyle? muted) {
    final groups = _groups;
    if (groups == null) {
      return _loading
          ? const [LinearProgressIndicator()]
          : [Text('Couldn\'t get the groups from Curbox.', style: muted)];
    }
    final what = action.targetLabel!.toLowerCase();
    if (groups.isEmpty) {
      return [
        Text('Curbox has no ${what}s yet. Make one in Curbox.', style: muted),
      ];
    }
    final known = groups.any((g) => g.id == _group);
    return [
      DropdownMenu<String>(
        // A new list of groups needs a new menu.
        key: ValueKey(action),
        expandedInsets: EdgeInsets.zero,
        requestFocusOnTap: false,
        label: Text(action.targetLabel!),
        initialSelection: known ? _group : null,
        dropdownMenuEntries: [
          for (final g in groups) DropdownMenuEntry(value: g.id, label: g.name),
        ],
        onSelected: (id) => setState(() {
          _group = id ?? '';
          _groupName = groups
              .firstWhere(
                (g) => g.id == id,
                orElse: () => const CurboxGroup('', ''),
              )
              .name;
          _resetTest();
        }),
      ),
      if (_group.isNotEmpty && !known)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '"$_groupName" is no longer in Curbox. Pick another one.',
            style: muted?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ];
  }
}

/// Every macro call (the last 200): what was asked, for which phase,
/// and what came back.
Future<void> openMacroLog(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const _MacroLogScreen()));

class _MacroLogScreen extends StatelessWidget {
  const _MacroLogScreen();

  Future<void> _clear(BuildContext context, AppSettings s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear the macro log?'),
        content: const Text('Every entry is removed. Macros are kept.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) s.clearMacroLog();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final log = s.macroLog.reversed.toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Macro log'),
            actions: [
              IconButton(
                tooltip: 'Clear log',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: log.isEmpty ? null : () => _clear(context, s),
              ),
            ],
          ),
          body: SafeArea(
            child: log.isEmpty
                ? _emptyNote(
                    context,
                    'No macro calls yet. Each one shows here: what was asked, '
                    'for which phase, and what came back.',
                  )
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: contentMaxWidth,
                      ),
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: log.length,
                        itemBuilder: (context, i) {
                          final e = log[i];
                          final when = _logTime(e.at);
                          final where = [
                            if (e.timer.isNotEmpty) e.timer,
                            if (e.phase.isNotEmpty) e.phase,
                          ].join(' › ');
                          return ListTile(
                            leading: Icon(
                              e.ok
                                  ? Icons.check_circle_outline
                                  : e.answer == 'SKIPPED'
                                  ? Icons.remove_circle_outline
                                  : Icons.error_outline,
                              color: e.ok
                                  ? scheme.primary
                                  : e.answer == 'SKIPPED'
                                  ? scheme.onSurfaceVariant
                                  : scheme.error,
                            ),
                            title: Text('${e.macro} · ${e.what}'),
                            subtitle: Text(
                              [
                                when,
                                where,
                                e.answer,
                              ].where((t) => t.isNotEmpty).join(' · '),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

/// "16:05:09" today, else "2 Dec 16:05:09".
String _logTime(DateTime t) {
  final now = DateTime.now();
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return today
      ? clockTime(t)
      : '${t.day} ${months[t.month - 1]} ${clockTime(t)}';
}

/// The parts of the macro guide.
enum _InfoPart {
  general('General'),
  automation('Automation app'),
  curbox('Curbox'),
  command('Command (computer)');

  const _InfoPart(this.label);
  final String label;
}

/// The macro guide: what macros are and how to use them, setting up an
/// automation app (with MacroDroid), and how Curbox macros work.
Future<void> showMacroInfo(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const _MacroInfoScreen()));

class _MacroInfoScreen extends StatefulWidget {
  const _MacroInfoScreen();

  @override
  State<_MacroInfoScreen> createState() => _MacroInfoScreenState();
}

class _MacroInfoScreenState extends State<_MacroInfoScreen> {
  _InfoPart _part = _InfoPart.general;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About Macros')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                DropdownMenu<_InfoPart>(
                  expandedInsets: EdgeInsets.zero,
                  requestFocusOnTap: false,
                  label: const Text('Topic'),
                  initialSelection: _part,
                  dropdownMenuEntries: [
                    for (final p in _InfoPart.values)
                      DropdownMenuEntry(value: p, label: p.label),
                  ],
                  onSelected: (p) {
                    if (p != null) setState(() => _part = p);
                  },
                ),
                const SizedBox(height: 16),
                ...switch (_part) {
                  _InfoPart.general => _general(context),
                  _InfoPart.automation => _automation(context),
                  _InfoPart.curbox => _curbox(context),
                  _InfoPart.command => _commandGuide(context),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _heading(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 4),
  child: Text(text, style: Theme.of(context).textTheme.titleSmall),
);

Widget _para(String text) =>
    Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text));

/// A numbered or bulleted line.
Widget _item(BuildContext context, String mark, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 24,
        child: Text(mark, style: Theme.of(context).textTheme.titleSmall),
      ),
      Expanded(child: Text(text)),
    ],
  ),
);

List<Widget> _general(BuildContext context) => [
  _para(
    'A macro is an action Pomodice runs when a phase starts or ends. On '
    'the phone: turning Curbox focus on, switching grayscale, or '
    'triggering an automation app such as MacroDroid, which can do almost '
    'anything on your phone. On a computer: running a command.',
  ),
  _heading(context, 'Using them'),
  _item(
    context,
    '1',
    'Create your macros in the Macros settings. Each has a type, its '
        'settings and an optional label.',
  ),
  _item(
    context,
    '2',
    'In a phase\'s editor, pick the number of macros that should fire at '
        'the start or end of the phase.',
  ),
  _item(
    context,
    '3',
    'They fire as the timer runs. Skipping a phase or stopping the timer '
        'counts as the end of the phase.',
  ),
  _heading(context, 'Tips'),
  _item(
    context,
    '•',
    'For something that should only last a phase, pair two macros: one '
        'that turns it on at the start, one that turns it off at the end '
        '(e.g. "Focus mode on" and "Focus mode off" in MacroDroid).',
  ),
  _item(
    context,
    '•',
    'Curbox macros at a phase\'s start undo themselves when it ends, so '
        'they need no partner.',
  ),
  _item(
    context,
    '•',
    'A one-off action, like sending yourself a note, needs only one macro.',
  ),
  _item(
    context,
    '•',
    'Tap the test button in the macro editor to try out a macro. The log '
        'on the Macros page lists every macro that fired and whether it '
        'worked.',
  ),
  _item(
    context,
    '•',
    'Automation app macros pass along data about the phase: whether it is '
        'starting or ending, its name, the next phase, the timer, the round '
        'and the phase\'s length. Your automation app can use them, e.g. in '
        'a notification.',
  ),
  _item(
    context,
    '•',
    'Automation app and Curbox macros run on the phone, Command macros on '
        'a computer. A backup carries them all, so each device runs its own '
        'kind. Automation app macros that tap on the screen need the phone '
        'unlocked.',
  ),
];

/// A line to copy, in a box with a Copy button.
Widget _code(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Material(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    borderRadius: BorderRadius.circular(8),
    child: ListTile(
      dense: true,
      title: SelectableText(
        text,
        style: const TextStyle(fontFamily: 'monospace'),
      ),
      trailing: IconButton(
        tooltip: 'Copy',
        icon: const Icon(Icons.copy),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: text));
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Copied')));
        },
      ),
    ),
  ),
);

List<Widget> _automation(BuildContext context) {
  return [
    _heading(context, 'Intro'),
    _para(
      'Automation apps (MacroDroid, Tasker, Easer, etc.) run actions on your '
      'phone when something happens. An Automation app macro lets a phase '
      'trigger one of them.',
    ),
    _heading(context, 'Usage'),
    _para(
      'The macro sends an Android broadcast that your automation app listens '
      'for. Every macro uses the same action:',
    ),
    _code(context, macroAction),
    _para(
      'Its extras tell your app which macro it is and about the phase. All '
      'are text:',
    ),
    _item(context, '•', 'macro: the macro name you gave it in Pomodice'),
    _item(context, '•', 'event: start or end'),
    _item(
      context,
      '•',
      'phase and next: this phase\'s name and the next one\'s',
    ),
    _item(
      context,
      '•',
      'timer, round, phase_number, and seconds (the phase\'s length, at the '
          'start)',
    ),
    _para(
      'To use an extra in MacroDroid, give it the value * in the trigger and '
      'save it into a variable. Actions can then use it, e.g. {lv=phase} in '
      'a notification\'s text.',
    ),
    _heading(context, 'Example: Do Not Disturb for each focus phase'),
    _item(
      context,
      '1',
      'In Pomodice, add two Automation app macros, named "Focus mode on" '
          'and "Focus mode off".',
    ),
    _item(
      context,
      '2',
      'In MacroDroid, add a macro with the trigger Intent received (under '
          'Connectivity), using the action above.',
    ),
    _item(
      context,
      '3',
      'In the trigger, add the extra "macro" with the value "Focus mode on", '
          'so only that macro triggers it.',
    ),
    _item(
      context,
      '4',
      'Add the action that turns Do Not Disturb on, and save.',
    ),
    _item(
      context,
      '5',
      'Do the same for "Focus mode off", with an action that turns Do Not '
          'Disturb off.',
    ),
    _item(
      context,
      '6',
      'In your focus phase, pick "Focus mode on" at the start and "Focus '
          'mode off" at the end. Then tap the test button in each macro\'s '
          'editor.',
    ),
  ];
}

List<Widget> _curbox(BuildContext context) => [
  _heading(context, 'Intro'),
  _para(
    'Curbox macros talk to Curbox directly, through its own API: no '
    'automation app needed. Curbox asks once to allow Pomodice. You can '
    'take that back in Curbox, under Reducers, Curbox API.',
  ),
  _para(
    'A Curbox macro can start a focus session with one of your focus '
    'groups, or switch one of Curbox\'s blockers on or off: an app blocker, '
    'grayscale or keyword group, the keyword or reel blocker, the reel '
    'counter, the UI hider, or Do Not Disturb. The presented groups are '
    'directly from Curbox.',
  ),
  _heading(context, 'Usage'),
  _item(
    context,
    '•',
    'At the start of a phase, it lasts for the phase. Focus runs until the '
        'phase ends, moving with pauses. A switch is put back as it was when '
        'the phase ends, is skipped or the timer stops. A focus session you '
        'started yourself with another group is left alone.',
  ),
  _item(
    context,
    '•',
    'At the end of a phase, it is a one-off change that stays, e.g. turning '
        'grayscale off for good. Focus sessions can only go at the start.',
  ),
  _heading(context, 'Good to know'),
  _item(
    context,
    '•',
    'Curbox\'s settings delay can hold back changes that loosen a '
        'restriction, like turning a blocker off. Stricter ones apply at '
        'once.',
  ),
  _item(
    context,
    '•',
    'If Android closes Pomodice during a phase, a switch may not be put '
        'back. Focus still ends on time.',
  ),
];

List<Widget> _commandGuide(BuildContext context) => [
  _heading(context, 'Intro'),
  _para(
    'A Command macro runs a shell command on your computer when a phase '
    'starts or ends: a desktop notification, Do Not Disturb, pausing '
    'music, or any script of your own. They run on Linux, macOS and '
    'Windows, not on the phone.',
  ),
  _heading(context, 'Usage'),
  _para(
    'The command runs with sh (cmd on Windows), as you, without a '
    'terminal. It gets the phase in these environment variables:',
  ),
  _item(context, '•', 'POMODICE_EVENT: start or end'),
  _item(
    context,
    '•',
    'POMODICE_PHASE and POMODICE_NEXT: this phase\'s name and the next '
        'one\'s',
  ),
  _item(
    context,
    '•',
    'POMODICE_TIMER, POMODICE_ROUND, POMODICE_PHASE_NUMBER, and '
        'POMODICE_SECONDS (the phase\'s length, at the start)',
  ),
  _item(context, '•', 'POMODICE_MACRO: the macro\'s name in Pomodice'),
  _para(
    'The log shows Done when it finished, Exit and its first error line '
    'when it failed, or Running when it was still going after 10 seconds '
    '(it is left to finish).',
  ),
  _heading(context, 'Examples'),
  _item(context, '•', 'A notification for each new phase:'),
  _code(context, 'notify-send "\$POMODICE_PHASE" "Next: \$POMODICE_NEXT"'),
  _item(context, '•', 'GNOME Do Not Disturb on, and off again:'),
  _code(
    context,
    'gsettings set org.gnome.desktop.notifications show-banners false',
  ),
  _code(
    context,
    'gsettings set org.gnome.desktop.notifications show-banners true',
  ),
  _item(context, '•', 'Pause music when a break starts:'),
  _code(context, 'playerctl pause'),
  _item(
    context,
    '',
    'Works with Spotify, browsers and most players. playerctl must be '
        'installed first (sudo apt install playerctl); without it the log '
        'shows "Exit 127: not found".',
  ),
];

/// Lets a phase pick its macros for the start or the end, on their own
/// page like the sound and vibration pickers. Returns the chosen ids (in
/// the macros' order), or null when closed without saving.
Future<List<String>?> pickMacros(
  BuildContext context, {
  required List<String> selected,
  required bool atEnd,
}) => Navigator.of(context).push<List<String>>(
  MaterialPageRoute(
    builder: (_) => _MacroPicker(selected: selected, atEnd: atEnd),
  ),
);

/// Whether [m] can fire at a phase's end: focus sessions need the phase.
bool _fitsEnd(Macro m) =>
    !(m.kind == MacroKind.curbox && m.curboxAction == CurboxAction.focus);

class _MacroPicker extends StatefulWidget {
  const _MacroPicker({required this.selected, required this.atEnd});

  final List<String> selected;
  final bool atEnd;

  @override
  State<_MacroPicker> createState() => _MacroPickerState();
}

class _MacroPickerState extends State<_MacroPicker> {
  late final Set<String> _selected = {...widget.selected};

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(
      () => _selected.contains(id) ? _selected.remove(id) : _selected.add(id),
    );
  }

  Future<void> _add() async {
    final m = await editMacro(context, null);
    if (m != null && mounted && (!widget.atEnd || _fitsEnd(m))) {
      setState(() => _selected.add(m.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final macros = [
          for (final m in s.macros)
            if (macroKindRuns(m.kind)) m,
        ];
        // Deleted ones drop out.
        _selected.removeWhere((id) => s.macroById(id) == null);
        // Other devices' macros aren't shown; keep the phase's choice.
        final elsewhere = [
          for (final m in s.macros)
            if (!macroKindRuns(m.kind) && _selected.contains(m.id)) m.id,
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.atEnd ? 'Macros at the end' : 'Macros at the start',
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, [
                    for (final m in macros)
                      if (_selected.contains(m.id)) m.id,
                    ...elsewhere,
                  ]),
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Add macro'),
          ),
          body: SafeArea(
            child: macros.isEmpty
                ? _emptyNote(
                    context,
                    'No macros yet. Add one to trigger an automation app, or '
                    'to switch Curbox focus and blockers.',
                  )
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: contentMaxWidth,
                      ),
                      child: ListView(
                        // Room under the last row for the Add button.
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                            child: Text(
                              widget.atEnd
                                  ? 'Fired when the phase ends, is skipped or the '
                                        'timer stops.'
                                  : 'Fired when the phase starts. Curbox macros '
                                        'last until it ends.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          for (final m in macros) _row(context, m),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, Macro m) {
    final theme = Theme.of(context);
    final allowed = !widget.atEnd || _fitsEnd(m);
    final on = allowed && _selected.contains(m.id);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      enabled: allowed,
      leading: Icon(
        on ? Icons.check_box : Icons.check_box_outline_blank,
        color: on
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(m.displayName),
      subtitle: Text(
        allowed
            ? [m.summary, ?macroElsewhere(m)].join(' · ')
            : 'Focus sessions can only start with a phase',
      ),
      trailing: IconButton(
        tooltip: 'Edit ${m.displayName}',
        icon: const Icon(Icons.edit_outlined),
        onPressed: () => editMacro(context, m),
      ),
      selected: on,
      onTap: () => _toggle(m.id),
    );
  }
}

/// An empty list's note, centred like the home screen's "No timers yet".
Widget _emptyNote(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}
