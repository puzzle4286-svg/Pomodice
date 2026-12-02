// Fires a macro: an Android broadcast that automation apps (MacroDroid's
// "Intent received" trigger, Tasker, Easer…) can react to.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/macro.dart';

const _channel = MethodChannel('pomodice/alerts');

/// Macros only work on Android.
bool get macrosSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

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
    'macro': macro.macroName,
    'macro_id': macro.id,
    'event': event,
    'phase': phase,
    'timer': timer,
    'next': next,
    'phase_number': '$phaseNumber',
    'round': '$round',
    'seconds': '$seconds',
  };
}

/// Sends [e]; true when Android took the broadcast.
Future<bool> fireMacro(MacroEvent e) async {
  if (!macrosSupported) return false;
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
