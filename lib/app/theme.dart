import 'package:material_ui/material_ui.dart';

class NatColors {
  static const background = Color(0xFF0A0C12);
  static const surface = Color(0xFF131722);
  static const surfaceElevated = Color(0xFF1C2233);
  static const border = Color(0xFF283044);
  static const accent = Color(0xFF4F8BFF);
  static const accentGlow = Color(0xFF7AA7FF);
  static const seerrPurple = Color(0xFF9B6BFF);
  static const success = Color(0xFF2DD4BF);
  static const warning = Color(0xFFFBBF24);
  static const danger = Color(0xFFF87171);
  static const textPrimary = Color(0xFFF5F7FB);
  static const textSecondary = Color(0xFF9CA6BA);
}

ThemeData buildNatTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: NatColors.background,
    colorScheme: const ColorScheme.dark(
      primary: NatColors.accent,
      secondary: NatColors.seerrPurple,
      surface: NatColors.surface,
      error: NatColors.danger,
      onPrimary: Colors.white,
      onSecondary: Colors.white,
      onSurface: NatColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: NatColors.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: NatColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: NatColors.border, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: NatColors.surfaceElevated,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: NatColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: NatColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: NatColors.accent, width: 2),
      ),
      labelStyle: const TextStyle(color: NatColors.textSecondary),
      hintStyle: const TextStyle(color: NatColors.textSecondary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: NatColors.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: NatColors.textPrimary,
        side: const BorderSide(color: NatColors.border, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: NatColors.surface,
      indicatorColor: NatColors.accent.withValues(alpha: 0.2),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? NatColors.accentGlow : NatColors.textSecondary,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: NatColors.surface,
      indicatorColor: NatColors.accent.withValues(alpha: 0.22),
      selectedIconTheme: const IconThemeData(color: NatColors.accentGlow),
      unselectedIconTheme: const IconThemeData(color: NatColors.textSecondary),
      selectedLabelTextStyle: const TextStyle(
        color: NatColors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: const TextStyle(
        color: NatColors.textSecondary,
        fontWeight: FontWeight.w500,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: NatColors.surfaceElevated,
      contentTextStyle: const TextStyle(color: NatColors.textPrimary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
