import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/preset_store.dart';
import '../engine/run_controller.dart';
import '../platform/window.dart';
import '../ui/home_screen.dart';
import '../ui/timer_screen.dart';
import 'settings.dart';
import 'theme/house_theme.dart';

/// Hands settings and presets to every screen.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.settings,
    required this.store,
    required this.runs,
    required super.child,
  });

  final AppSettings settings;
  final PresetStore store;

  /// The running timer (see [RunController]).
  final RunController runs;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope old) =>
      settings != old.settings || store != old.store || runs != old.runs;
}

class PomodiceApp extends StatelessWidget {
  PomodiceApp({
    super.key,
    required this.settings,
    required this.store,
    RunController? runs,
  }) : runs = runs ?? RunController(settings);

  final AppSettings settings;
  final PresetStore store;
  final RunController runs;

  static final navigator = GlobalKey<NavigatorState>();

  /// Shows messages that don't belong to one screen (e.g. updates).
  static final messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    return AppScope(
      settings: settings,
      store: store,
      runs: runs,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final filter = styleFilter(settings.style);
          return MaterialApp(
            title: 'Pomodice',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(
              settings.appearance,
              settings.accent,
              style: settings.style,
            ),
            scrollBehavior: const MaterialScrollBehavior().copyWith(
              overscroll: false,
              dragDevices: PointerDeviceKind.values.toSet(),
            ),
            navigatorKey: navigator,
            scaffoldMessengerKey: messenger,
            builder: (context, child) {
              // Escape goes back a screen (or closes a dialog or menu),
              // asking first where a screen has unsaved changes.
              // P toggles the pin (desktop), unless you're typing.
              final app = Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.keyP): _TogglePinIntent(),
                },
                child: Actions(
                  actions: {_TogglePinIntent: _TogglePinAction(settings)},
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): () =>
                          navigator.currentState?.maybePop(),
                    },
                    child: child!,
                  ),
                ),
              );
              return filter == null
                  ? app
                  : ColorFiltered(colorFilter: filter, child: app);
            },
            home: _RunWatcher(runs: runs, child: const HomeScreen()),
          );
        },
      ),
    );
  }
}

class _TogglePinIntent extends Intent {
  const _TogglePinIntent();
}

/// Disabled while a text field has focus, so the key is let through and
/// "p" gets typed instead.
class _TogglePinAction extends Action<_TogglePinIntent> {
  _TogglePinAction(this.settings);

  final AppSettings settings;

  @override
  bool isEnabled(_TogglePinIntent intent) {
    if (!isDesktop) return false;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null) return true;
    return focus.widget is! EditableText &&
        focus.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  @override
  void invoke(_TogglePinIntent intent) =>
      settings.alwaysOnTop = !settings.alwaysOnTop;
}

/// Shows the timer screen whenever a timer runs without one, e.g. started
/// from the home-screen widget while the app was closed or in the
/// background.
class _RunWatcher extends StatefulWidget {
  const _RunWatcher({required this.runs, required this.child});

  final RunController runs;
  final Widget child;

  @override
  State<_RunWatcher> createState() => _RunWatcherState();
}

class _RunWatcherState extends State<_RunWatcher> {
  @override
  void initState() {
    super.initState();
    widget.runs.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    widget.runs.removeListener(_check);
    super.dispose();
  }

  bool _scheduled = false;

  void _check() {
    if (_scheduled) return;
    final run = widget.runs.run;
    if (run == null ||
        run.finished ||
        TimerScreen.runningPresetId == run.preset.id) {
      return;
    }
    // After this frame: the old timer screen may still be leaving.
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final now = widget.runs.run;
      final nav = PomodiceApp.navigator.currentState;
      if (!mounted || nav == null || now == null || now.finished) return;
      // A screen for another timer closes itself when it is replaced.
      if (TimerScreen.runningPresetId == now.preset.id) return;
      nav.popUntil((r) => r.isFirst);
      // Marked now: the screen only sets it once built.
      TimerScreen.runningPresetId = now.preset.id;
      nav.push(
        MaterialPageRoute(builder: (_) => TimerScreen(preset: now.preset)),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
