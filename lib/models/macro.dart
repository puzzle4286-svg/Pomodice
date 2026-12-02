// Macros: hooks a phase can fire at its start or end. On the phone, an
// automation macro sends an Android broadcast that an automation app
// (MacroDroid, Tasker, Easer…) listens for, and a Curbox macro changes
// something in Curbox for the phase through Curbox's API. On a computer,
// a command macro runs a shell command.

import 'dart:math';

/// What a macro talks to.
enum MacroKind {
  /// Sends a broadcast for an automation app (MacroDroid, Tasker…).
  broadcast('Automation app'),

  /// Changes something in Curbox for the phase, through its own API.
  curbox('Curbox'),

  /// Runs a shell command on the computer.
  command('Command');

  const MacroKind(this.label);
  final String label;

  static MacroKind byName(String? n) => n == 'curboxFocus'
      ? MacroKind.curbox
      : values.firstWhere((k) => k.name == n, orElse: () => broadcast);
}

/// What a Curbox macro does. Focus starts a session for the phase; the
/// others are switches, set for the phase and put back afterwards.
enum CurboxAction {
  focus(
    'Focus session',
    'Focus with one of your focus groups for the phase',
    command: 'START_FOCUS',
    listKind: 'FOCUS_GROUPS',
    targetLabel: 'Focus group',
  ),
  appBlocker(
    'App blocker group',
    'Switch one app blocker group',
    command: 'SET_APP_BLOCKER_GROUP',
    listKind: 'APP_BLOCKER_GROUPS',
    targetLabel: 'App blocker group',
  ),
  grayscale(
    'Grayscale group',
    'Switch one grayscale group',
    command: 'SET_GRAYSCALE_GROUP',
    listKind: 'GRAYSCALE_GROUPS',
    targetLabel: 'Grayscale group',
  ),
  keywordGroup(
    'Keyword group',
    'Switch one keyword group; it needs the keyword blocker on',
    command: 'SET_KEYWORD_GROUP',
    listKind: 'KEYWORD_GROUPS',
    targetLabel: 'Keyword group',
  ),
  keywordBlocker(
    'Keyword blocker',
    'Switch the keyword blocker as a whole',
    command: 'SET_KEYWORD_BLOCKER',
    statusKey: 'keywordBlocker',
  ),
  reelBlocker(
    'Reel blocker',
    'Switch the reel blocker',
    command: 'SET_REEL_BLOCKER',
    statusKey: 'reelBlocker',
  ),
  reelCounter(
    'Reel counter',
    'Switch reel counting',
    command: 'SET_REEL_COUNTER',
    statusKey: 'reelCounter',
  ),
  uiHider(
    'UI hider',
    'Switch the UI hider; not in Curbox\'s Play Store build',
    command: 'SET_UI_HIDER',
    statusKey: 'uiHider',
  ),
  dnd(
    'Do Not Disturb',
    'Through Curbox, which needs Do Not Disturb access',
    command: 'SET_DND',
  );

  const CurboxAction(
    this.label,
    this.description, {
    required this.command,
    this.listKind,
    this.targetLabel,
    this.statusKey,
  });

  final String label;
  final String description;

  /// The API command that does it.
  final String command;

  /// For a group: Curbox's list of them, and what one is called.
  final String? listKind;
  final String? targetLabel;

  /// For a global switch: its field in Curbox's STATUS, to put it back.
  final String? statusKey;

  bool get needsTarget => listKind != null;

  /// Focus is a session, everything else a switch.
  bool get isSwitch => this != focus;

  static CurboxAction byName(String? n) =>
      values.firstWhere((a) => a.name == n, orElse: () => focus);
}

class Macro {
  const Macro({
    required this.id,
    this.name = '',
    this.kind = MacroKind.broadcast,
    this.macroName = '',
    this.curboxAction = CurboxAction.focus,
    this.curboxGroup = '',
    this.curboxGroupName = '',
    this.curboxEnable = true,
    this.command = '',
  });

  final String id;

  /// The label shown in Pomodice; may be empty (see [displayName]).
  final String name;
  final MacroKind kind;

  /// For a broadcast: what the automation app matches on (the `macro`
  /// extra).
  final String macroName;

  final CurboxAction curboxAction;

  /// The Curbox group (focus, app blocker…) id and its name when picked.
  final String curboxGroup;
  final String curboxGroupName;

  /// For a Curbox switch: on (true) or off during the phase.
  final bool curboxEnable;

  /// For a command macro: the shell command it runs.
  final String command;

  Macro copyWith({String? name, String? macroName}) => Macro(
    id: id,
    name: name ?? this.name,
    kind: kind,
    macroName: macroName ?? this.macroName,
    curboxAction: curboxAction,
    curboxGroup: curboxGroup,
    curboxGroupName: curboxGroupName,
    curboxEnable: curboxEnable,
    command: command,
  );

  /// A switch with its state: "Gray on", "Reel blocker off".
  String curboxSwitchName(bool enable) =>
      '${curboxAction.needsTarget ? curboxGroupName : curboxAction.label} '
      '${enable ? 'on' : 'off'}';

  /// The label, or what it does: "Curbox focus", "Reel blocker on",
  /// "Social apps off"…
  String get displayName {
    if (name.isNotEmpty) return name;
    if (kind == MacroKind.broadcast) return macroName;
    if (kind == MacroKind.command) {
      final c = command.trim().split('\n').first;
      return c.length > 30 ? '${c.substring(0, 29)}…' : c;
    }
    final a = curboxAction;
    if (a == CurboxAction.focus) return 'Curbox focus';
    final what = a.needsTarget && curboxGroupName.isNotEmpty
        ? curboxGroupName
        : a.label;
    return '$what ${curboxEnable ? 'on' : 'off'}';
  }

  /// "Curbox · Focus session · Test group", "Curbox · Grayscale group ·
  /// Evening · on", "Curbox · Reel blocker · off", or "Automation app ·
  /// Signal note".
  String get summary {
    if (kind == MacroKind.broadcast) return 'Automation app · $macroName';
    if (kind == MacroKind.command) {
      return 'Command · ${command.trim().split('\n').first}';
    }
    final a = curboxAction;
    final group = curboxGroupName.isEmpty ? 'no group' : curboxGroupName;
    return [
      'Curbox',
      a.label,
      if (a.needsTarget) group,
      if (a.isSwitch) curboxEnable ? 'on' : 'off',
    ].join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (kind != MacroKind.broadcast) 'kind': kind.name,
    if (kind == MacroKind.broadcast) 'macroName': macroName,
    if (kind == MacroKind.curbox) 'action': curboxAction.name,
    if (curboxGroup.isNotEmpty) 'curboxGroup': curboxGroup,
    if (curboxGroupName.isNotEmpty) 'curboxGroupName': curboxGroupName,
    if (!curboxEnable) 'enable': false,
    if (kind == MacroKind.command) 'command': command,
  };

  static Macro? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final name = j['name'];
    if (id is! String || name is! String) return null;
    final kind = MacroKind.byName(j['kind'] as String?);
    return Macro(
      id: id,
      name: name,
      kind: kind,
      // Before labels, the name was also what the app matched on.
      macroName:
          j['macroName'] as String? ??
          (kind == MacroKind.broadcast ? name : ''),
      curboxAction: CurboxAction.byName(j['action'] as String?),
      curboxGroup: j['curboxGroup'] as String? ?? '',
      curboxGroupName: j['curboxGroupName'] as String? ?? '',
      curboxEnable: j['enable'] as bool? ?? true,
      command: j['command'] as String? ?? '',
    );
  }

  static String newId() =>
      'm${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(1 << 16)}';
}

/// One macro call, for the log in Settings → Macros: what was asked and
/// what came back.
class MacroLogEntry {
  const MacroLogEntry({
    required this.at,
    required this.macro,
    required this.what,
    required this.answer,
    this.phase = '',
    this.timer = '',
  });

  final DateTime at;

  /// The macro's display name.
  final String macro;

  /// What was asked: "Broadcast at phase start", "Gray on"…
  final String what;

  /// What came back: Sent, OK, Done, Running, SKIPPED, DENIED, FAILED,
  /// UNAVAILABLE, "Exit 1: …"…
  final String answer;

  /// The phase and timer it was for; "Test" for a test from the editor.
  final String phase;
  final String timer;

  bool get ok => const {'OK', 'Sent', 'Done', 'Running'}.contains(answer);

  Map<String, dynamic> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'macro': macro,
    'what': what,
    'answer': answer,
    if (phase.isNotEmpty) 'phase': phase,
    if (timer.isNotEmpty) 'timer': timer,
  };

  static MacroLogEntry? fromJson(Object? j) {
    if (j is! Map || j['at'] is! int) return null;
    return MacroLogEntry(
      at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      macro: j['macro'] as String? ?? '',
      what: j['what'] as String? ?? '',
      answer: j['answer'] as String? ?? '',
      phase: j['phase'] as String? ?? '',
      timer: j['timer'] as String? ?? '',
    );
  }
}

/// The broadcast action every macro is sent with. Fixed, so it is the
/// same for the release and dev builds.
const macroAction = 'io.github.puzzle4286svg.pomodice.MACRO';
