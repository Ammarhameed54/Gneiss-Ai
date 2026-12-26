import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Accents named after the minerals in the app's artwork.
///
/// They carry meaning everywhere: [kyanite] is the text model and [garnet] is
/// the image model.
@immutable
class Minerals extends ThemeExtension<Minerals> {
  const Minerals({
    required this.kyanite,
    required this.garnet,
    required this.muted,
  });

  final Color kyanite;
  final Color garnet;
  final Color muted;

  static const light = Minerals(
    kyanite: Color(0xFF2C5C9A),
    garnet: Color(0xFF8E2842),
    muted: Color(0xFF56625F),
  );

  static const dark = Minerals(
    kyanite: Color(0xFF6AA2EA),
    garnet: Color(0xFFC2415F),
    muted: Color(0xFF9CA8A5),
  );

  static Minerals of(BuildContext context) =>
      Theme.of(context).extension<Minerals>()!;

  @override
  Minerals copyWith() => this;

  @override
  Minerals lerp(Minerals? other, double t) {
    if (other == null) return this;
    return Minerals(
      kyanite: Color.lerp(kyanite, other.kyanite, t)!,
      garnet: Color.lerp(garnet, other.garnet, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

const _display = 'Bricolage Grotesque';

ThemeData buildTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final minerals = isLight ? Minerals.light : Minerals.dark;
  final ground = isLight ? const Color(0xFFEDF0EE) : const Color(0xFF111416);
  final surface = isLight ? const Color(0xFFFAFBFA) : const Color(0xFF1A1F22);
  final raised = isLight ? const Color(0xFFDFE5E2) : const Color(0xFF272E32);
  final ink = isLight ? const Color(0xFF14191B) : const Color(0xFFE8ECE9);
  final onAccent = isLight ? Colors.white : const Color(0xFF111416);

  final colors =
      ColorScheme.fromSeed(
        seedColor: Minerals.light.kyanite,
        brightness: brightness,
      ).copyWith(
        primary: minerals.kyanite,
        onPrimary: onAccent,
        secondary: minerals.garnet,
        onSecondary: Colors.white,
        surface: ground,
        onSurface: ink,
        onSurfaceVariant: minerals.muted,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: surface,
        surfaceContainerHighest: raised,
        outline: minerals.muted,
        outlineVariant: raised,
      );

  TextStyle display(double size, double weight, {double height = 1.1}) =>
      TextStyle(
        fontFamily: _display,
        fontSize: size,
        height: height,
        letterSpacing: -size * 0.02,
        fontVariations: [
          FontVariation('wght', weight),
          FontVariation('opsz', size.clamp(12, 96)),
        ],
        color: ink,
      );

  // Start from the platform's own label style, so buttons keep its font.
  final label = Typography.material2021(platform: defaultTargetPlatform)
      .englishLike
      .labelLarge!
      .merge(
        (isLight
                ? Typography.material2021(platform: defaultTargetPlatform).black
                : Typography.material2021(platform: defaultTargetPlatform)
                      .white)
            .labelLarge,
      )
      .copyWith(letterSpacing: 0);

  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: ground,
    extensions: [minerals],
    textTheme: TextTheme(
      displaySmall: display(34, 700, height: 1.08),
      headlineMedium: display(28, 700),
      titleLarge: display(22, 650),
      titleMedium: display(17, 600, height: 1.25),
      bodyLarge: const TextStyle(fontSize: 16, height: 1.5, letterSpacing: 0),
      bodyMedium: const TextStyle(fontSize: 15, height: 1.45, letterSpacing: 0),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.4,
        letterSpacing: 0,
        color: minerals.muted,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: ground,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: display(24, 700),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: raised,
      height: 68,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surface,
      selectedColor: ink,
      disabledColor: surface,
      showCheckmark: false,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: label.copyWith(
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ground : ink,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: minerals.kyanite, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        textStyle: label.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: ground),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
