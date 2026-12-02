// Settings → Macros: the list page, the macro editor, the info dialog
// (with MacroDroid setup) and the picker a phase uses to choose one.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app.dart';
import '../models/macro.dart';
import '../platform/curbox.dart';
import '../platform/macros.dart';
import 'home_screen.dart' show contentMaxWidth;

/// Settings → Macros: every macro, to add, edit or delete. Phases pick
/// one in their editor.
class MacrosScreen extends StatelessWidget {
  const MacrosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final macros = s.macros;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Macros'),
            actions: [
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
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                child: ListView(
                  // Room under the last row for the Add button.
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Text(
                        macros.isEmpty
                            ? 'No macros yet. A macro can trigger an '
                                  'automation app such as MacroDroid, or '
                                  'switch Curbox focus and blockers for a phase.'
                            : 'Phases choose their macro in the phase editor.',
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
                        subtitle: Text(m.summary),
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
};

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
      macroName: curbox ? '' : _macroName.text.trim(),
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
  };

  void _save() {
    if (!_valid) return;
    Navigator.pop(context, (macro: _macro(), delete: false));
  }

  Future<void> _test() async {
    final m = _macro();
    String? answer;
    if (m.kind == MacroKind.broadcast) {
      await fireMacro(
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
    } else if (m.curboxAction == CurboxAction.focus) {
      answer = await startCurboxFocus(
        m.curboxGroup,
        DateTime.now().add(const Duration(minutes: 1)),
      );
    } else {
      // Switch it for 10 seconds, then put it back.
      final r = await setCurboxSwitch(
        m.curboxAction,
        target: m.curboxGroup,
        enable: m.curboxEnable,
      );
      answer = r.answer;
      if (r.answer == 'OK') {
        final back = r.was ?? !m.curboxEnable;
        if (back != m.curboxEnable) {
          Future.delayed(
            const Duration(seconds: 10),
            () => setCurboxSwitch(
              m.curboxAction,
              target: m.curboxGroup,
              enable: back,
            ),
          );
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
    final ready = kind == MacroKind.broadcast || (curbox && action != null);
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
                    for (final k in MacroKind.values)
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
                          'How the macro shows in Pomodice. Empty: '
                          '"${_macro().copyWith(name: '').displayName}".',
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
                  const SizedBox(height: 8),
                  Text(_explanation(kind!, action), style: muted),
                  if (macrosSupported) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.play_arrow_outlined),
                        label: Text(switch (action) {
                          _ when !curbox => 'Send a test',
                          CurboxAction.focus => 'Test: 1 minute of focus',
                          _ => 'Test: switch it for 10 seconds',
                        }),
                        onPressed: _valid ? _test : null,
                      ),
                    ),
                    if (_tests > 0)
                      Text(
                        _testResult(curbox, action),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: curbox && _testAnswer != 'OK'
                              ? scheme.error
                              : scheme.primary,
                        ),
                      ),
                  ],
                ],
                if (widget.initial != null) ...[
                  const SizedBox(height: 32),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete macro'),
                      onPressed: () =>
                          Navigator.pop(context, (macro: null, delete: true)),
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

  String _explanation(MacroKind kind, CurboxAction? action) {
    if (kind == MacroKind.broadcast) {
      return 'Fires at the moment set in Settings → Macros (phase start or '
          'end). Stopping the timer counts as the end of the current phase. '
          'See ⓘ on the Macros page for MacroDroid setup.';
    }
    if (action == CurboxAction.focus) {
      return 'Focus is on during each phase that uses it: on when the phase '
          'starts, off when it ends, is skipped or the timer stops.';
    }
    return 'Set when each phase that uses it starts, and put back as it was '
        'when the phase ends, is skipped or the timer stops. Curbox\'s '
        'settings delay can hold back a change that loosens a restriction.';
  }

  String _testResult(bool curbox, CurboxAction? action) {
    if (!curbox) {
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
          'screen; you can take it back in Curbox → Reducers → Curbox API.',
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

/// What macros are, how the timing works, and how to set up MacroDroid.
Future<void> showMacroInfo(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) {
    final theme = Theme.of(context);
    Widget step(String n, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Text(n, style: theme.textTheme.titleSmall),
          ),
          Expanded(child: Text(text)),
        ],
      ),
    );
    return AlertDialog(
      scrollable: true,
      title: const Text('Macros'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'A phase can fire a macro. Choose when in Settings: at phase '
            'start or phase end, or Off for none. Each phase picks its '
            'macro in the phase editor. Phone only.',
          ),
          const SizedBox(height: 16),
          Text('Curbox', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text(
            'Starts a focus session, or switches a blocker group, grayscale, '
            'the reel blocker and more, while the phase runs. Switches are '
            'put back as they were when the phase ends, is skipped or the '
            'timer stops. Curbox asks once to allow Pomodice.',
          ),
          const SizedBox(height: 16),
          Text(
            'Automation app (MacroDroid)',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          step(
            '1',
            'Add an Automation app macro here with a macro name, e.g. '
                '"Signal note", and pick it in a phase.',
          ),
          step(
            '2',
            'In MacroDroid, add a macro with the trigger Connectivity → '
                'Intent received.',
          ),
          step('3', 'Action: paste the text below.'),
          Material(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            child: ListTile(
              dense: true,
              title: const SelectableText(
                macroAction,
                style: TextStyle(fontFamily: 'monospace'),
              ),
              trailing: IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy),
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: macroAction));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Copied')));
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          step(
            '4',
            'Add the extra "macro" with your macro name as its value, so '
                'only that macro triggers it.',
          ),
          step(
            '5',
            'Save the extras you need into variables: phase (its name), '
                'event (start or end), next, timer, round, phase_number, seconds.',
          ),
          step('6', 'Add your actions, then use Send a test here to try it.'),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  },
);

/// Lets a phase pick a macro, on its own page like the sound and
/// vibration pickers. Returns a record whose value is the chosen id, or
/// null for None; a null record means closed without saving.
Future<({String? value})?> pickMacro(
  BuildContext context, {
  String? selected,
}) => Navigator.of(context).push<({String? value})>(
  MaterialPageRoute(builder: (_) => _MacroPicker(selected: selected)),
);

class _MacroPicker extends StatefulWidget {
  const _MacroPicker({this.selected});

  final String? selected;

  @override
  State<_MacroPicker> createState() => _MacroPickerState();
}

class _MacroPickerState extends State<_MacroPicker> {
  /// Null = None.
  late String? _selected = widget.selected;

  void _choose(String? id) {
    if (id != _selected) HapticFeedback.selectionClick();
    setState(() => _selected = id);
  }

  Future<void> _add() async {
    final m = await editMacro(context, null);
    if (m != null && mounted) _choose(m.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final macros = s.macros;
        // A deleted choice falls back to None.
        if (_selected != null && s.macroById(_selected) == null) {
          _selected = null;
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('Macro'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, (value: _selected)),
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
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                child: ListView(
                  // Room under the last row for the Add button.
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Text(
                        macros.isEmpty
                            ? 'No macros yet. Add one to trigger an '
                                  'automation app, or to switch Curbox focus '
                                  'and blockers for this phase.'
                            : 'Automation macros fire at the moment set in '
                                  'Settings (phase start or end); Curbox macros '
                                  'last the whole phase.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _option(context, null, 'None'),
                    for (final m in macros)
                      _option(
                        context,
                        m.id,
                        m.displayName,
                        subtitle: m.summary,
                        onEdit: () => editMacro(context, m),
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

  /// Same row as the sound and vibration pickers, with an edit button.
  Widget _option(
    BuildContext context,
    String? id,
    String title, {
    String? subtitle,
    VoidCallback? onEdit,
  }) {
    final theme = Theme.of(context);
    final selected = id == _selected;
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
      trailing: onEdit == null
          ? null
          : IconButton(
              tooltip: 'Edit $title',
              icon: const Icon(Icons.edit_outlined),
              onPressed: onEdit,
            ),
      selected: selected,
      onTap: () => _choose(id),
    );
  }
}
