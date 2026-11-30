import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/preset_store.dart';
import '../platform/window.dart';
import '../ui/home_screen.dart';
import 'settings.dart';
import 'theme/house_theme.dart';

/// Hands settings and presets to every screen.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.settings,
    required this.store,
    required super.child,
  });

  final AppSettings settings;
  final PresetStore store;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope old) =>
      settings != old.settings || store != old.store;
}

class PomodiceApp extends StatelessWidget {
  const PomodiceApp({super.key, required this.settings, required this.store});

  final AppSettings settings;
  final PresetStore store;

  static final navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return AppScope(
      settings: settings,
      store: store,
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
            home: const HomeScreen(),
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
