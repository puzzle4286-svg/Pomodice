import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/models/macro.dart';
import 'package:pomodice/platform/macros.dart';

void main() {
  const m = Macro(
    id: 'c',
    kind: MacroKind.command,
    command: 'notify-send "\$POMODICE_PHASE"',
  );

  test('command macros survive JSON and name themselves', () {
    final back = Macro.fromJson(m.toJson())!;
    expect(back.kind, MacroKind.command);
    expect(back.command, m.command);
    expect(back.displayName, 'notify-send "\$POMODICE_PHASE"');
    expect(back.summary, startsWith('Command · notify-send'));
  });

  test('each device runs its own kinds', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(macroKindRuns(MacroKind.command), isTrue);
    expect(macroKindRuns(MacroKind.broadcast), isFalse);
    expect(macroKindRuns(MacroKind.curbox), isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(macroKindRuns(MacroKind.command), isFalse);
    expect(macroKindRuns(MacroKind.broadcast), isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  test('the phase reaches the command as POMODICE_ variables', () {
    const e = MacroEvent(
      macro: m,
      event: 'start',
      phase: 'Focus',
      timer: 'Study',
      next: 'Rest',
      phaseNumber: 2,
      round: 3,
      seconds: 60,
    );
    expect(e.environment, containsPair('POMODICE_PHASE', 'Focus'));
    expect(e.environment, containsPair('POMODICE_EVENT', 'start'));
    expect(e.environment, containsPair('POMODICE_PHASE_NUMBER', '2'));
    expect(e.environment['POMODICE_MACRO'], m.displayName);
  });

  group('runCommand', skip: Platform.isWindows, () {
    test('Done, with the variables set', () async {
      final dir = await Directory.systemTemp.createTemp('pomodice');
      final out = '${dir.path}/out';
      expect(
        await runCommand('printf "%s" "\$POMODICE_PHASE" > $out', {
          'POMODICE_PHASE': 'Focus',
        }),
        'Done',
      );
      expect(File(out).readAsStringSync(), 'Focus');
      await dir.delete(recursive: true);
    });

    test('a failure gives its exit code and first error line', () async {
      expect(
        await runCommand('echo nope >&2; echo more >&2; exit 3', {}),
        'Exit 3: nope',
      );
      expect(await runCommand('exit 4', {}), 'Exit 4');
      expect(await runCommand('  ', {}), 'Failed: no command');
    });

    test('a long command is logged as Running and left alone', () async {
      commandWait = const Duration(milliseconds: 200);
      expect(await runCommand('sleep 2', {}), 'Running');
      commandWait = const Duration(seconds: 10);
    });
  });
}
