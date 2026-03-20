// ═══════════════════════════════════════════════════════════════════
// MUSHAF AL-MADINAH THEME — Authentic Islamic Design System
// ═══════════════════════════════════════════════════════════════════
// Inspired by the King Fahd Complex Mushaf Al-Madinah print edition
// Color palette, typography, borders, ornaments all match closely.
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ─────────────────────────────────────────────────────────────────────
// COLOR PALETTE — Mushaf Al-Madinah authentic colors
// ─────────────────────────────────────────────────────────────────────
class MushafColors {
  MushafColors._();

  // Page background — warm cream/ivory like printed mushaf paper
  static const pageBackground   = Color(0xFFFDF8EF);
  static const pageShadow       = Color(0xFFEAE0CC);

  // Border & ornament gold
  static const borderGold       = Color(0xFFB8860B);
  static const borderGoldLight  = Color(0xFFDAA520);
  static const ornamentGold     = Color(0xFFC8A84B);
  static const ornamentDark     = Color(0xFF8B6914);

  // Quran text — near-black brown like printed ink
  static const textPrimary      = Color(0xFF1A0A00);
  static const textSecondary    = Color(0xFF3D2B0A);
  static const textLight        = Color(0xFF6B5030);

  // Surah header — deep green (Madinah binding color)
  static const headerGreen      = Color(0xFF1A5C3A);
  static const headerGreenDark  = Color(0xFF0D3B26);
  static const headerGreenLight = Color(0xFF2D7D46);

  // Word status colors (for recitation overlay)
  static const wordCorrect      = Color(0xFF2E7D32);  // dark green
  static const wordAlmost       = Color(0xFFF57F17);  // amber
  static const wordWrong        = Color(0xFFC62828);  // dark red
  static const wordMissing      = Color(0xFF9E9E9E);  // grey
  static const wordPending      = Color(0xFF1A0A00);  // same as text
  static const wordActive       = Color(0xFF1565C0);  // blue glow

  // Tajweed colors
  static const tajweedGhunnah   = Color(0xFF00796B);  // teal — غنة
  static const tajweedMadd      = Color(0xFF1565C0);  // blue — مد
  static const tajweedQalqalah  = Color(0xFF6A1B9A);  // purple — قلقلة
  static const tajweedIkhfa     = Color(0xFF558B2F);  // green — إخفاء

  // UI accent
  static const accentGold       = Color(0xFFC8A84B);
  static const accentGoldBg     = Color(0xFFFFF8E1);
  static const accentGreen      = Color(0xFF1A5C3A);
  static const accentRed        = Color(0xFFC62828);

  // Dark mode equivalents
  static const darkBackground   = Color(0xFF1A1209);
  static const darkSurface      = Color(0xFF2A1F10);
  static const darkBorder       = Color(0xFF6B5030);
  static const darkText         = Color(0xFFF5E6CC);
}

// ─────────────────────────────────────────────────────────────────────
// TYPOGRAPHY — Quran-optimized text styles
// ─────────────────────────────────────────────────────────────────────
class MushafText {
  MushafText._();

  // Main Quran text — Mushaf page display
  static const TextStyle quranLarge = TextStyle(
    fontFamily: 'Scheherazade',
    fontSize:   26,
    height:     2.2,
    color:      MushafColors.textPrimary,
    fontWeight: FontWeight.normal,
    letterSpacing: 0,
  );

  static const TextStyle quranMedium = TextStyle(
    fontFamily: 'Scheherazade',
    fontSize:   22,
    height:     2.0,
    color:      MushafColors.textPrimary,
    fontWeight: FontWeight.normal,
  );

  static const TextStyle quranSmall = TextStyle(
    fontFamily: 'Scheherazade',
    fontSize:   18,
    height:     1.9,
    color:      MushafColors.textPrimary,
  );

  // Surah name header
  static const TextStyle surahName = TextStyle(
    fontFamily: 'Scheherazade',
    fontSize:   24,
    height:     1.4,
    color:      MushafColors.ornamentGold,
    fontWeight: FontWeight.bold,
    letterSpacing: 1.5,
  );

  // Basmala
  static const TextStyle basmala = TextStyle(
    fontFamily: 'Scheherazade',
    fontSize:   24,
    height:     1.6,
    color:      MushafColors.textPrimary,
    fontWeight: FontWeight.normal,
  );

  // Page number, juz label
  static const TextStyle pageInfo = TextStyle(
    fontFamily: 'Amiri',
    fontSize:   12,
    color:      MushafColors.textLight,
    height:     1.4,
  );

  // UI labels (Arabic)
  static const TextStyle uiLabel = TextStyle(
    fontFamily: 'Cairo',
    fontSize:   14,
    color:      MushafColors.textPrimary,
    height:     1.5,
  );

  static const TextStyle uiSmall = TextStyle(
    fontFamily: 'Cairo',
    fontSize:   11,
    color:      MushafColors.textLight,
    height:     1.4,
  );

  static const TextStyle uiTitle = TextStyle(
    fontFamily: 'Cairo',
    fontSize:   18,
    fontWeight: FontWeight.bold,
    color:      MushafColors.textPrimary,
    height:     1.5,
  );
}

// ─────────────────────────────────────────────────────────────────────
// APP THEME
// ─────────────────────────────────────────────────────────────────────
class AppTheme {
  AppTheme._();

  static ThemeData get lightTheme => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor:   MushafColors.headerGreen,
      primary:     MushafColors.headerGreen,
      secondary:   MushafColors.ornamentGold,
      surface:     MushafColors.pageBackground,
      background:  MushafColors.pageBackground,
    ),
    scaffoldBackgroundColor: MushafColors.pageBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor:  MushafColors.headerGreen,
      foregroundColor:  Colors.white,
      elevation:        0,
      centerTitle:      true,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Scheherazade',
        fontSize:   20,
        color:      Colors.white,
        fontWeight: FontWeight.bold,
      ),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor:      MushafColors.pageBackground,
      selectedItemColor:    MushafColors.headerGreen,
      unselectedItemColor:  MushafColors.textLight,
      selectedLabelStyle:   TextStyle(fontFamily: 'Cairo', fontSize: 11),
      unselectedLabelStyle: TextStyle(fontFamily: 'Cairo', fontSize: 11),
      elevation: 12,
    ),
    cardTheme: CardTheme(
      color:         MushafColors.pageBackground,
      elevation:     2,
      shadowColor:   MushafColors.pageShadow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: MushafColors.headerGreen,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: MushafColors.headerGreen,
        textStyle: const TextStyle(fontFamily: 'Cairo'),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: MushafColors.pageShadow,
      thickness: 1,
    ),
    fontFamily: 'Cairo',
  );

  static ThemeData get darkTheme => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor:   MushafColors.headerGreen,
      brightness:  Brightness.dark,
      primary:     MushafColors.headerGreenLight,
      secondary:   MushafColors.ornamentGold,
      surface:     MushafColors.darkSurface,
      background:  MushafColors.darkBackground,
    ),
    scaffoldBackgroundColor:    MushafColors.darkBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor:  MushafColors.headerGreenDark,
      foregroundColor:  Colors.white,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Scheherazade',
        fontSize: 20,
        color: Colors.white,
        fontWeight: FontWeight.bold,
      ),
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor:     MushafColors.darkSurface,
      selectedItemColor:   MushafColors.ornamentGold,
      unselectedItemColor: MushafColors.darkText.withOpacity(0.5),
    ),
    fontFamily: 'Cairo',
  );
}

// ─────────────────────────────────────────────────────────────────────
// APP CONSTANTS
// ─────────────────────────────────────────────────────────────────────
class AppConfig {
  AppConfig._();

  // API endpoints — update these for production deploy
  static const String apiBase  = 'http://localhost:8000';
  static const String wsBase   = 'ws://localhost:8000';
  static const String wsLive   = '$wsBase/ws/recitation/live';

  // Audio recording config
  static const int    sampleRate      = 16000;
  static const int    channels        = 1;
  static const int    bitRate         = 128000;
  static const int    chunkMs         = 500;   // send chunk every 500ms

  // Quran dataset
  static const int    totalSurahs     = 114;
  static const int    totalAyahs      = 6236;

  // Mushaf page display
  static const double mushafPadding   = 16.0;
  static const double borderWidth     = 8.0;
  static const double innerBorderW    = 2.0;
}
