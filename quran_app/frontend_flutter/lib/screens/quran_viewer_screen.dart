// ═══════════════════════════════════════════════════════════════════
// QURAN VIEWER SCREEN — Redirect wrapper
// ═══════════════════════════════════════════════════════════════════
// This screen is superseded by MushafReaderScreen.
// It redirects immediately to MushafReaderScreen so that any old
// '/quran' route still works.
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'mushaf_reader_screen.dart';

class QuranViewerScreen extends StatelessWidget {
  final int surahNumber;
  final int ayahNumber;

  const QuranViewerScreen({
    super.key,
    this.surahNumber = 1,
    this.ayahNumber  = 1,
  });

  @override
  Widget build(BuildContext context) {
    // Redirect to the full MushafReaderScreen
    return MushafReaderScreen(
      initialSurah: surahNumber,
      initialAyah:  ayahNumber,
      initialPage:  1,
    );
  }
}
