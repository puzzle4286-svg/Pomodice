import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodice/models/preset.dart';
import 'package:pomodice/ui/steps_editor.dart';

void main() {
  testWidgets('an endless group is named in the other groups\' editors', (
    tester,
  ) async {
    const warmUp = PhaseGroup(
      label: 'Warm-Up',
      steps: [FixedPhase(label: 'A', seconds: 1)],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: GroupEditorScreen(
          initial: const PhaseGroup(
            label: 'Outer',
            steps: [
              warmUp,
              PhaseGroup(
                label: 'Pomodoro',
                repeat: 0,
                steps: [FixedPhase(label: 'B', seconds: 1)],
              ),
            ],
          ),
          color: Colors.blue,
          startsTimer: true,
          endlessOutside: const ['Main'],
        ),
      ),
    );
    expect(find.text('Main is set to run endless.'), findsOneWidget);
    expect(find.text('Pomodoro is set to run endless.'), findsOneWidget);

    // A group inside, opened from here, hears of both, but not of itself.
    await tester.tap(find.text('Warm-Up'));
    await tester.pumpAndSettle();
    expect(find.text('Main is set to run endless.'), findsOneWidget);
    expect(find.text('Pomodoro is set to run endless.'), findsOneWidget);
    expect(find.text('Warm-Up is set to run endless.'), findsNothing);
  });
}
