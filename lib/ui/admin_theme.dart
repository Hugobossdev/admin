import 'package:flutter/material.dart';

import 'admin_tokens.dart';

// fromSeed seul teintait toutes les surfaces en rose et rendait l'action
// principale marron : chaque rôle est donc fixé explicitement.
ThemeData adminTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AdminColors.brand).copyWith(
    primary: AdminColors.action,
    onPrimary: Colors.white,
    primaryContainer: AdminColors.softBrand,
    onPrimaryContainer: AdminColors.onSoftBrand,
    secondary: AdminColors.muted,
    onSecondary: Colors.white,
    secondaryContainer: AdminColors.softBrand,
    onSecondaryContainer: AdminColors.onSoftBrand,
    error: AdminColors.errorText,
    surface: AdminColors.surface,
    onSurface: AdminColors.ink,
    onSurfaceVariant: AdminColors.muted,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: AdminColors.canvas,
    surfaceContainerHigh: const Color(0xFFF2F4F7),
    surfaceContainerHighest: const Color(0xFFEAECF0),
    outline: const Color(0xFFD0D5DD),
    outlineVariant: AdminColors.hairline,
    surfaceTint: Colors.transparent,
  );
  final control = BorderRadius.circular(AdminRadius.control);
  const hairline = BorderSide(color: AdminColors.hairline);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Manrope',
  );
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: AdminColors.canvas,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: AdminColors.ink,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    dividerTheme: const DividerThemeData(color: AdminColors.hairline, space: 1),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AdminRadius.card),
        side: hairline,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: control, borderSide: hairline),
      enabledBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: hairline,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: const BorderSide(color: AdminColors.action, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: control),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(40, 40),
        foregroundColor: AdminColors.ink,
        side: const BorderSide(color: Color(0xFFD0D5DD)),
        shape: RoundedRectangleBorder(borderRadius: control),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: AdminColors.action),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AdminColors.softBrand,
      side: hairline,
      shape: RoundedRectangleBorder(borderRadius: control),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: AdminColors.action,
      unselectedLabelColor: AdminColors.muted,
      indicatorColor: AdminColors.brand,
      dividerColor: AdminColors.hairline,
    ),
    dataTableTheme: const DataTableThemeData(
      headingTextStyle: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 12,
        color: AdminColors.muted,
      ),
      dividerThickness: 1,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AdminColors.ink,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AdminColors.action,
      selectionColor: AdminColors.brand.withValues(alpha: 0.25),
      selectionHandleColor: AdminColors.action,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
    popupMenuTheme: const PopupMenuThemeData(color: Colors.white),
    drawerTheme: const DrawerThemeData(backgroundColor: Colors.white),
    snackBarTheme: const SnackBarThemeData(backgroundColor: AdminColors.ink),
  );
}
