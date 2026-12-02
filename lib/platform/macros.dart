// Fires a macro: on Android a broadcast that automation apps (MacroDroid's
// "Intent received" trigger, Tasker, Easer…) can react to; on a computer
// a shell command, with the phase in POMODICE_* environment variables.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/macro.dart';

const _channel = MethodChannel('pomodice/alerts');

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

bool get _desktop =>
    !kIsWeb &&
    const {
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }.contains(defaultTargetPlatform);

/// Whether any macros run here: phone macros on Android, commands on a
/// computer.
bool get macrosSupported => _android || _desktop;

/// Whether macros of [k] run on this device. Others are kept (a backup
/// moves them between devices) but don't fire.
bool macroKindRuns(MacroKind k) => k == MacroKind.command ? _desktop : _android;

/// What a macro broadcast carries, as string extras.
class MacroEvent {
  const MacroEvent({
    required this.macro,
    required this.event,
    required this.phase,
    required this.timer,
    this.next = '',
    this.phaseNumber = 0,
    this.round = 1,
    this.seconds = 0,
  });

  final Macro macro;

  /// "start" or "end".
  final String event;

  /// The phase's name ("Focus").
  final String phase;

  /// The timer (preset) name.
  final String timer;

  /// The next phase's name; empty at the end of a run-once timer.
  final String next;
  final int phaseNumber;
  final int round;

  /// The phase's length (at start) in seconds.
  final int seconds;

  Map<String, String> get extras => {
    'macro': macro.kind == MacroKind.command
        ? macro.displayName
        : macro.macroName,
    'macro_id': macro.id,
    'event': event,
    'phase': phase,
    'timer': timer,
    'next': next,
    'phase_number': '$phaseNumber',
    'round': '$round',
    'seconds': '$seconds',
  };

  /// For a command: POMODICE_EVENT=start, POMODICE_PHASE=Focus…
  Map<String, String> get environment => {
    for (final MapEntry(:key, :value) in extras.entries)
      'POMODICE_${key.toUpperCase()}': value,
  };
}

/// Fires [e]'s macro and says what came back: Sent or Not sent for a
/// broadcast; for a command, see [runCommand].
Future<String> fireMacro(MacroEvent e) async {
  if (!macroKindRuns(e.macro.kind)) return 'Not on this device';
  if (e.macro.kind == MacroKind.command) {
    return runCommand(e.macro.command, e.environment);
  }
  return await _broadcast(e) ? 'Sent' : 'Not sent';
}

/// How long a command may run before it is logged as still Running.
@visibleForTesting
Duration commandWait = const Duration(seconds: 10);

/// Runs [command] with sh (cmd on Windows) and [environment] added.
/// Answers Done, "Exit 2: …" (with the first error line), Running (still going after
/// [commandWait]; it is left to finish) or "Failed: …".
Future<String> runCommand(
  String command,
  Map<String, String> environment,
) async {
  if (command.trim().isEmpty) return 'Failed: no command';
  try {
    final p = await Process.start(Platform.isWindows ? 'cmd' : '/bin/sh', [
      Platform.isWindows ? '/c' : '-c',
      command,
    ], environment: environment);
    final err = StringBuffer();
    // Drain both, so a chatty command never blocks on a full pipe.
    p.stdout.drain<void>();
    final errDone = p.stderr
        .transform(utf8.decoder)
        .forEach((t) => err.length < 2000 ? err.write(t) : null);
    final code = await p.exitCode.timeout(commandWait, onTimeout: () => -1);
    if (code == -1) return 'Running';
    await errDone.timeout(const Duration(seconds: 1), onTimeout: () {});
    if (code == 0) return 'Done';
    final line = err.toString().trim().split('\n').first;
    return line.isEmpty ? 'Exit $code' : 'Exit $code: $line';
  } catch (err) {
    return 'Failed: $err';
  }
}

/// Sends [e] as a broadcast; true when Android took it.
Future<bool> _broadcast(MacroEvent e) async {
  try {
    await _channel.invokeMethod<void>('sendMacro', {
      'action': macroAction,
      'extras': e.extras,
    });
    return true;
  } catch (err) {
    debugPrint('Could not send macro ${e.macro.macroName}: $err');
    return false;
  }
}
