import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/preset_store.dart';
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

class RandoroApp extends StatelessWidget {
  const RandoroApp({super.key, required this.settings, required this.store});

  final AppSettings settings;
  final PresetStore store;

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
            title: 'Randoro',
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
            builder: filter == null
                ? null
                : (context, child) =>
                      ColorFiltered(colorFilter: filter, child: child),
            home: const HomeScreen(),
          );
        },
      ),
    );
  }
}
