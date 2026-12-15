import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Theme, ThemeData, ThemeExtension;

/// Full themes. Classic is free; the rest need Pro.
enum ThemeId { classic, midnight, sand, royal }

/// Accent choices. Blue (Classic) is free. None may be red or green, so money
/// colours always keep their meaning.
enum AccentId { theme, blue, indigo, purple, pink, orange, teal, graphite }

enum Appearance { system, light, dark }

/// App icons offered through Android activity-aliases.
enum AppIconId { blue, black, sand, gold }

const Map<ThemeId, String> themeNames = {
  ThemeId.classic: 'Classic',
  ThemeId.midnight: 'Midnight',
  ThemeId.sand: 'Sand',
  ThemeId.royal: 'Royal',
};

const Map<AccentId, String> accentNames = {
  AccentId.theme: 'Theme default',
  AccentId.blue: 'Classic Blue',
  AccentId.indigo: 'Indigo',
  AccentId.purple: 'Purple',
  AccentId.pink: 'Pink',
  AccentId.orange: 'Orange',
  AccentId.teal: 'Teal',
  AccentId.graphite: 'Graphite',
};

const Map<AppIconId, String> appIconNames = {
  AppIconId.blue: 'Blue',
  AppIconId.black: 'Black',
  AppIconId.sand: 'Sand',
  AppIconId.gold: 'Gold',
};

/// (light, dark) accent pairs.
const Map<AccentId, (Color, Color)> accentColors = {
  AccentId.blue: (Color(0xFF007AFF), Color(0xFF0A84FF)),
  AccentId.indigo: (Color(0xFF5856D6), Color(0xFF5E5CE6)),
  AccentId.purple: (Color(0xFFAF52DE), Color(0xFFBF5AF2)),
  AccentId.pink: (Color(0xFFFF2D55), Color(0xFFFF375F)),
  AccentId.orange: (Color(0xFFFF9500), Color(0xFFFF9F0A)),
  AccentId.teal: (Color(0xFF30B0C7), Color(0xFF40C8E0)),
  AccentId.graphite: (Color(0xFF8E8E93), Color(0xFF98989D)),
};

/// Every colour a screen may use. Screens never hard-code colours; they read
/// `AppTheme.of(context)`.
class AppTheme extends ThemeExtension<AppTheme> {
  const AppTheme({
    required this.brightness,
    required this.background,
    required this.card,
    required this.fill,
    required this.text,
    required this.secondaryText,
    required this.separator,
    required this.accent,
    required this.moneyIn,
    required this.moneyOut,
    required this.warning,
    this.cardBorder,
  });

  final Brightness brightness;
  final Color background;
  final Color card;

  /// Secondary fill inside cards: tracks, segmented controls, text boxes.
  final Color fill;
  final Color text;
  final Color secondaryText;
  final Color separator;
  final Color accent;
  final Color moneyIn;
  final Color moneyOut;
  final Color warning;

  /// Set when cards are the same colour as the background (Midnight).
  final Color? cardBorder;

  bool get isDark => brightness == Brightness.dark;

  /// Text/icon colour to put on top of the accent.
  /// White on the accent (the iOS look) whenever it is readable for button
  /// text (3:1); black only on light accents such as Sand dark.
  Color get onAccent => contrastRatio(const Color(0xFFFFFFFF), accent) >= 3
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF000000);

  /// A light wash of the accent, for tinted buttons and pills.
  Color get accentWash =>
      Color.alphaBlend(accent.withValues(alpha: isDark ? 0.22 : 0.12), card);
  Color get inWash =>
      Color.alphaBlend(moneyIn.withValues(alpha: isDark ? 0.22 : 0.12), card);
  Color get outWash =>
      Color.alphaBlend(moneyOut.withValues(alpha: isDark ? 0.22 : 0.12), card);

  /// Accent as readable text (4.5:1) on the card and the background:
  /// darkened in light mode, lightened in dark mode, only as far as needed.
  Color get accentText {
    var c = HSLColor.fromColor(accent);
    bool ok(Color x) =>
        contrastRatio(x, card) >= 4.5 && contrastRatio(x, background) >= 4.5;
    for (var i = 0; i < 20 && !ok(c.toColor()); i++) {
      final l = c.lightness + (isDark ? 0.03 : -0.03);
      c = c.withLightness(l.clamp(0, 1));
    }
    return c.toColor();
  }

  static AppTheme of(BuildContext context) =>
      Theme.of(context).extension<AppTheme>() ??
      AppTheme.build(ThemeId.classic, AccentId.blue, Brightness.light);

  /// Builds the palette for a theme, accent and brightness.
  factory AppTheme.build(ThemeId id, AccentId accent, Brightness b) {
    final dark = b == Brightness.dark;
    // Money colours are fixed in every theme. Light mode uses the accessible
    // green so it stays readable on white.
    final moneyIn = dark ? const Color(0xFF34C759) : const Color(0xFF248A3D);
    final moneyOut = dark ? const Color(0xFFFF453A) : const Color(0xFFD70015);
    final warning = dark ? const Color(0xFFFF9F0A) : const Color(0xFFC93400);

    AppTheme base;
    switch (id) {
      case ThemeId.classic:
        base = AppTheme(
          brightness: b,
          background: dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7),
          card: dark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF),
          fill: dark ? const Color(0xFF2C2C2E) : const Color(0xFFE9E9EE),
          text: dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
          secondaryText: dark
              ? const Color(0xFF98989F)
              : const Color(0xFF636366),
          separator: dark ? const Color(0xFF38383A) : const Color(0xFFC6C6C8),
          accent: dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
          moneyIn: moneyIn,
          moneyOut: moneyOut,
          warning: warning,
        );
      case ThemeId.midnight:
        base = AppTheme(
          brightness: b,
          background: dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
          card: dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
          fill: dark ? const Color(0xFF1C1C1E) : const Color(0xFFEFEFF4),
          text: dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
          secondaryText: dark
              ? const Color(0xFF98989F)
              : const Color(0xFF636366),
          separator: dark ? const Color(0xFF2C2C2E) : const Color(0xFFD1D1D6),
          accent: dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
          moneyIn: moneyIn,
          moneyOut: moneyOut,
          warning: warning,
          cardBorder: dark ? const Color(0xFF2C2C2E) : const Color(0xFFD1D1D6),
        );
      case ThemeId.sand:
        base = AppTheme(
          brightness: b,
          background: dark ? const Color(0xFF1A1612) : const Color(0xFFF5F1E8),
          card: dark ? const Color(0xFF27211B) : const Color(0xFFFFFDF8),
          fill: dark ? const Color(0xFF352D25) : const Color(0xFFECE5D6),
          text: dark ? const Color(0xFFF5F1E8) : const Color(0xFF2B2118),
          secondaryText: dark
              ? const Color(0xFFB8AB97)
              : const Color(0xFF6B5D4C),
          separator: dark ? const Color(0xFF43392E) : const Color(0xFFDCD2C0),
          accent: dark ? const Color(0xFFC8A97E) : const Color(0xFFA2845E),
          moneyIn: moneyIn,
          moneyOut: moneyOut,
          warning: warning,
        );
      case ThemeId.royal:
        base = AppTheme(
          brightness: b,
          background: dark ? const Color(0xFF050B1F) : const Color(0xFFF1F3F8),
          card: dark ? const Color(0xFF0F1A3D) : const Color(0xFFFFFFFF),
          fill: dark ? const Color(0xFF1B2752) : const Color(0xFFE5E9F2),
          text: dark ? const Color(0xFFFFFFFF) : const Color(0xFF0B1530),
          secondaryText: dark
              ? const Color(0xFFA9B3D1)
              : const Color(0xFF4A5470),
          separator: dark ? const Color(0xFF26315C) : const Color(0xFFCBD1E0),
          accent: dark ? const Color(0xFFD4A017) : const Color(0xFFB8890F),
          moneyIn: moneyIn,
          moneyOut: moneyOut,
          warning: warning,
        );
    }
    if (accent == AccentId.theme) return base;
    final pair = accentColors[accent]!;
    return base.copyWith(accent: dark ? pair.$2 : pair.$1);
  }

  @override
  AppTheme copyWith({Color? accent}) => AppTheme(
    brightness: brightness,
    background: background,
    card: card,
    fill: fill,
    text: text,
    secondaryText: secondaryText,
    separator: separator,
    accent: accent ?? this.accent,
    moneyIn: moneyIn,
    moneyOut: moneyOut,
    warning: warning,
    cardBorder: cardBorder,
  );

  @override
  AppTheme lerp(covariant AppTheme? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppTheme(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: l(background, other.background),
      card: l(card, other.card),
      fill: l(fill, other.fill),
      text: l(text, other.text),
      secondaryText: l(secondaryText, other.secondaryText),
      separator: l(separator, other.separator),
      accent: l(accent, other.accent),
      moneyIn: l(moneyIn, other.moneyIn),
      moneyOut: l(moneyOut, other.moneyOut),
      warning: l(warning, other.warning),
      cardBorder: (cardBorder == null && other.cardBorder == null)
          ? null
          : Color.lerp(cardBorder ?? card, other.cardBorder ?? other.card, t),
    );
  }

  /// The Cupertino theme matching this palette.
  CupertinoThemeData cupertino() => CupertinoThemeData(
    brightness: brightness,
    primaryColor: accent,
    primaryContrastingColor: onAccent,
    scaffoldBackgroundColor: background,
    barBackgroundColor: card.withValues(alpha: 0.92),
    // Built from Cupertino's own styles (inherit: false) so the nav bar's
    // push/pop transition can blend titles and back buttons.
    textTheme: CupertinoTextThemeData(
      primaryColor: accent,
      textStyle: _base.textStyle.copyWith(
        color: text,
        fontSize: 17,
        letterSpacing: -0.2,
      ),
      actionTextStyle: _base.actionTextStyle.copyWith(color: accentText),
      navActionTextStyle: _base.navActionTextStyle.copyWith(color: accentText),
      navLargeTitleTextStyle: _base.navLargeTitleTextStyle.copyWith(
        color: text,
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
      navTitleTextStyle: _base.navTitleTextStyle.copyWith(
        color: text,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      tabLabelTextStyle: _base.tabLabelTextStyle.copyWith(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  static const CupertinoTextThemeData _base = CupertinoTextThemeData();

  /// Wraps [child] so `AppTheme.of` works below it.
  Widget wrap(Widget child) => Theme(
    data: ThemeData(brightness: brightness, extensions: [this]),
    child: child,
  );
}

/// WCAG contrast ratio between two colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Shared text styles.
class AppText {
  static TextStyle hero(AppTheme t) => TextStyle(
    fontSize: 38,
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
    color: t.text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  static TextStyle title(AppTheme t) =>
      TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: t.text);
  static TextStyle body(AppTheme t) => TextStyle(fontSize: 17, color: t.text);
  static TextStyle sub(AppTheme t) =>
      TextStyle(fontSize: 14, color: t.secondaryText);
  static TextStyle small(AppTheme t) => TextStyle(
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    color: t.secondaryText,
  );
  static TextStyle section(AppTheme t) => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: t.secondaryText,
    letterSpacing: 0.3,
  );
  static TextStyle amount(AppTheme t, {Color? color, double size = 17}) =>
      TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: color ?? t.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}
