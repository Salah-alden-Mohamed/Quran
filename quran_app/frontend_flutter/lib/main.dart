// ═══════════════════════════════════════════════════════════════════
// MAIN — مصحف القرآن الذكي v3.0
// ═══════════════════════════════════════════════════════════════════
// Mushaf Al-Madinah style Quran app with AI recitation correction
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/home_screen.dart';
import 'screens/surah_list_screen.dart';
import 'screens/mushaf_reader_screen.dart';
import 'screens/recitation_screen.dart';
import 'screens/memorization_screen.dart';
import 'screens/progress_screen.dart';
import 'screens/search_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Portrait-only (like a real Mushaf)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Transparent status bar + warm system nav
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor:                     Colors.transparent,
    statusBarIconBrightness:            Brightness.light,
    systemNavigationBarColor:           MushafColors.pageBackground,
    systemNavigationBarIconBrightness:  Brightness.dark,
  ));

  runApp(const ProviderScope(child: QuranAIApp()));
}

class QuranAIApp extends StatelessWidget {
  const QuranAIApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title:                     'مصحف القرآن الذكي',
      debugShowCheckedModeBanner: false,
      theme:     AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,

      // RTL for Arabic
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),

      // ── Routes ──────────────────────────────────────────────────
      initialRoute: '/',
      onGenerateRoute: (settings) {
        switch (settings.name) {

          // Home
          case '/':
            return _slide(const HomeScreen());

          // Surah list
          case '/surahs':
          case '/quran':
            return _slide(const SurahListScreen());

          // Mushaf reader (page-by-page)
          case '/mushaf':
            final args = settings.arguments as Map<String, dynamic>?;
            return _slide(MushafReaderScreen(
              initialSurah: args?['surah'] as int? ?? 1,
              initialAyah:  args?['ayah']  as int? ?? 1,
              initialPage:  args?['page']  as int? ?? 1,
            ));

          // Recitation (AI assessment)
          case '/recitation':
            final args = settings.arguments as Map<String, dynamic>?;
            return _slide(RecitationScreen(
              surahNumber: args?['surah'] as int? ?? 1,
              ayahNumber:  args?['ayah']  as int? ?? 1,
            ));

          // Memorization trainer
          case '/memorize':
            final args = settings.arguments as Map<String, dynamic>?;
            return _slide(MemorizationScreen(
              surahNumber: args?['surah']     as int? ?? 1,
              ayahStart:   args?['ayahStart'] as int? ?? 1,
              ayahEnd:     args?['ayahEnd']   as int? ?? 7,
            ));

          // Progress & stats
          case '/progress':
            return _slide(const ProgressScreen());

          // Search
          case '/search':
            return _slide(const SearchScreen());

          default:
            return _slide(const HomeScreen());
        }
      },
    );
  }

  // Slide-in transition (RTL-aware)
  static PageRoute _slide(Widget page) => PageRouteBuilder(
    pageBuilder: (_, a1, a2) => page,
    transitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: (_, anim, __, child) {
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1, 0),
          end:   Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      );
    },
  );
}
