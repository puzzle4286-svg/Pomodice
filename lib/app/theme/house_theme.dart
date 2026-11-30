// House UI theme, ready to copy into lib/app/theme/. Taken from
// Lifestring's app_settings.dart, app_theme.dart, neon.dart and shared widgets.
// Wire-up in MaterialApp:
//   theme: buildTheme(s.appearance, s.accent, style: s.style),
//   scrollBehavior: const MaterialScrollBehavior().copyWith(
//     overscroll: false, dragDevices: PointerDeviceKind.values.toSet()),
//   builder: switch (styleFilter(s.style)) {
//     final f? => (context, child) => ColorFiltered(colorFilter: f, child: child),
//     null => null },

import 'package:flutter/material.dart';

// ---- Settings enums ---------------------------------------------------
enum AppearanceMode { light, dark, black }

/// How colourful the app is, in the order shown in Settings.
enum AppStyle {
  /// Colours as they are.
  flat,

  /// Glowing highlights.
  neon,

  /// Everything in shades of grey, activities included; no accent.
  grayscale;

  /// Whether the whole app is shown without colour.
  bool get colourless => this == grayscale;
}

/// Predefined accent palettes, each defined by a Material 3 seed. Stored by
/// name, so new values can be appended without affecting saved settings.
enum AccentPalette {
  teal('Teal', 0xFF00897B),
  blue('Blue', 0xFF1E88E5),
  violet('Violet', 0xFF7E57C2),
  amber('Amber', 0xFFFFA000),
  rose('Rose', 0xFFD81B60),
  indigo('Indigo', 0xFF3949AB),
  cyan('Cyan', 0xFF00ACC1),
  green('Green', 0xFF43A047),
  lime('Lime', 0xFF9E9D24),
  orange('Orange', 0xFFF4511E),
  red('Red', 0xFFE53935),
  pink('Pink', 0xFFEC407A),
  brown('Brown', 0xFF6D4C41),
  slate('Slate', 0xFF546E7A);

  const AccentPalette(this.label, this.seed);

  final String label;

  /// ARGB seed colour.
  final int seed;
}

/// Content colours for user-created items (distinct on light/dark/black).
const List<int> contentColors = [
  0xFF4CAF50, // green
  0xFF2196F3, // blue
  0xFFFF9800, // orange
  0xFF9C27B0, // purple
  0xFFF44336, // red
  0xFF00BCD4, // cyan
  0xFFFFC107, // amber
  0xFFE91E63, // pink
  0xFF795548, // brown
  0xFF607D8B, // blue grey
];

/// Colour of the system "Unavailable" activity.
const int unavailableColor = 0xFF9E9E9E;

/// Colour of the built-in "Default" activity.
const int defaultActivityColor = 0xFF90A4AE;

/// Over-limit red (the dark error colour is too pale on bars).
const overLimitColor = Color(0xFFFF1744);

/// White or black, whichever reads on [c].
Color onColor(Color c) =>
    ThemeData.estimateBrightnessForColor(c) == Brightness.dark
    ? Colors.white
    : Colors.black;

// ---- Theme ------------------------------------------------------------

/// Colour matrix that turns any colour into its grey of equal luminance
/// (Rec. 709 weights). Applied to the whole app, and to the home-screen
/// widget's tiles, in Grayscale.
const List<double> grayscaleMatrix = [
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// The whole-app colour filter for [style], or null for none.
ColorFilter? styleFilter(AppStyle style) => switch (style) {
  AppStyle.grayscale => const ColorFilter.matrix(grayscaleMatrix),
  AppStyle.flat || AppStyle.neon => null,
};

/// Builds the Material 3 theme for an appearance mode, accent palette and
/// style. Neon adds the [Neon] extension that widgets use for their glow;
/// Grayscale ignores the accent.
ThemeData buildTheme(
  AppearanceMode mode,
  AccentPalette accent, {
  AppStyle style = AppStyle.flat,
}) {
  final brightness = mode == AppearanceMode.light
      ? Brightness.light
      : Brightness.dark;
  final neon = style == AppStyle.neon;
  var scheme = switch (style) {
    AppStyle.grayscale => ColorScheme.fromSeed(
      seedColor: Colors.grey,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ),
    AppStyle.flat || AppStyle.neon => ColorScheme.fromSeed(
      seedColor: Color(accent.seed),
      brightness: brightness,
    ),
  };
  if (mode == AppearanceMode.black) {
    // True black for OLED; containers stay just distinguishable from it.
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0A0A0A),
      surfaceContainer: const Color(0xFF111111),
      surfaceContainerHigh: const Color(0xFF181818),
      surfaceContainerHighest: const Color(0xFF202020),
    );
  }
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    extensions: [Neon(enabled: neon)],
    navigationBarTheme: neon
        ? NavigationBarThemeData(
            iconTheme: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? IconThemeData(
                      color: scheme.onSecondaryContainer,
                      shadows: Neon.textGlowFor(scheme.primary),
                    )
                  : IconThemeData(color: scheme.onSurfaceVariant),
            ),
          )
        : null,
  );
}

// ---- Neon extension ---------------------------------------------------

/// The optional Neon look, carried in the theme so any widget can ask
/// for it without passing settings around.
///
/// Off: every helper returns nothing, so widgets look exactly as without
/// Neon. On: coloured elements get a soft glow in their own colour.
@immutable
class Neon extends ThemeExtension<Neon> {
  const Neon({required this.enabled});

  final bool enabled;

  static const off = Neon(enabled: false);

  /// Whether Neon is on for [context]'s theme.
  static bool of(BuildContext context) =>
      Theme.of(context).extension<Neon>()?.enabled ?? false;

  /// Glow around a box in [color]; empty when Neon is off.
  static List<BoxShadow> boxGlow(
    BuildContext context,
    Color color, {
    double strength = 1,
  }) => of(context) ? boxGlowFor(color, strength: strength) : const [];

  /// Two layers: a tight bright halo and a wide soft one.
  static List<BoxShadow> boxGlowFor(Color color, {double strength = 1}) => [
    BoxShadow(
      color: color.withValues(alpha: (0.75 * strength).clamp(0.0, 1.0)),
      blurRadius: 6 * strength,
    ),
    BoxShadow(
      color: color.withValues(alpha: (0.45 * strength).clamp(0.0, 1.0)),
      blurRadius: 22 * strength,
      spreadRadius: 1 * strength,
    ),
  ];

  /// Glow for text and icons in [color]; null when Neon is off.
  static List<Shadow>? textGlow(BuildContext context, Color color) =>
      of(context) ? textGlowFor(color) : null;

  static List<Shadow> textGlowFor(Color color) => [
    Shadow(color: color.withValues(alpha: 0.8), blurRadius: 8),
    Shadow(color: color.withValues(alpha: 0.5), blurRadius: 24),
  ];

  /// Blur for painting a glow layer under a shape in a [CustomPainter].
  static const MaskFilter painterGlow = MaskFilter.blur(BlurStyle.normal, 7);

  @override
  Neon copyWith({bool? enabled}) => Neon(enabled: enabled ?? this.enabled);

  @override
  Neon lerp(Neon? other, double t) => other == null || t < 0.5 ? this : other;
}

// ---- Shared widgets ---------------------------------------------------

/// The heading of a Settings group (Theme, Home-screen, Data): in the
/// accent colour and bold, so groups stand apart from their subheadings.
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// A subheading within a Settings group (e.g. Theme → Style): smaller,
/// italic and muted.
class SettingsSubheading extends StatelessWidget {
  const SettingsSubheading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(
        fontStyle: FontStyle.italic,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// The small coloured circle that stands for an item in lists, pickers
/// and headers. Glows in its colour with Neon.
class ActivityDot extends StatelessWidget {
  const ActivityDot({super.key, required this.color, this.size = 12});

  final Color color;

  /// Diameter in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        // Strong for its size: a weaker glow is invisible on a small dot.
        boxShadow: Neon.boxGlow(context, color, strength: 1.1),
      ),
    );
  }
}

/// The look of an item everywhere in the app: tinted background in the
/// activity colour with a thick coloured bar on the left (as in History).
class EntryStrip extends StatelessWidget {
  const EntryStrip({
    super.key,
    required this.color,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  });

  final Color color;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        border: Border(left: BorderSide(color: color, width: 6)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (!Neon.of(context)) return box;
    // A glowing tube along the coloured edge.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              boxShadow: Neon.boxGlowFor(color, strength: 0.6),
            ),
          ),
        ),
        box,
      ],
    );
  }
}

/// A one-line entry: activity name and a trailing value (usually a duration).
class EntryStripRow extends StatelessWidget {
  const EntryStripRow({
    super.key,
    required this.color,
    required this.name,
    required this.trailing,
  });

  final Color color;
  final String name;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: EntryStrip(
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: text.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              trailing,
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
