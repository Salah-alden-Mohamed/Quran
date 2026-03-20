// ═══════════════════════════════════════════════════════════════════
// MUSHAF PAGE WIDGET — Authentic Mushaf Al-Madinah Layout
// ═══════════════════════════════════════════════════════════════════
// Renders a single Quran page exactly like the printed Mushaf:
//  • Cream/ivory paper background
//  • Ornate double gold border (outer thick + inner thin)
//  • Surah name header box (gold border, green text)
//  • Bismillah centered at top (when applicable)
//  • Quran text in justified lines (Scheherazade font)
//  • Ayah number markers (decorated circles with Arabic numerals)
//  • Juz/Hizb markers in margins
//  • Page number + surah name in footer
//  • Per-word color overlay for recitation feedback
// ═══════════════════════════════════════════════════════════════════

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────
// TAJWEED COLOR ENGINE
// ─────────────────────────────────────────────────────────────────────
// Colors based on standard tajweed color coding (Warsh/Hafs traditions)
//
// ┌─────────────────────────────────────────────────────────────────┐
// │  Rule              │  Color   │  Description                    │
// ├─────────────────────────────────────────────────────────────────┤
// │  Ghunna            │  Green   │  Nasal sound (2 counts)         │
// │  Ikhfa             │  Cyan    │  Partial concealment            │
// │  Idgham            │  Orange  │  Merging letters                │
// │  Iqlab             │  Pink    │  Substitution (ن→م before ب)   │
// │  Qalqalah          │  Blue    │  Echo sound on stop consonants  │
// │  Madd (extended)   │  Purple  │  Elongated vowels               │
// │  Lam shamsiyya     │  Brown   │  Solar ل assimilation           │
// └─────────────────────────────────────────────────────────────────┘
class TajweedEngine {
  // Tajweed category enum
  static TajweedRule? classify(String word) {
    if (word.isEmpty) return null;
    // Strip tashkeel for pattern matching
    final clean = _stripTashkeel(word);

    // ── Ghunna (نّ / مّ — doubled nasal with shaddah) ──────────────
    if (_hasGhunna(word))          return TajweedRule.ghunna;

    // ── Iqlab (ن before ب) ─────────────────────────────────────────
    if (_hasIqlab(clean))          return TajweedRule.iqlab;

    // ── Idgham ─────────────────────────────────────────────────────
    if (_hasIdgham(clean))         return TajweedRule.idgham;

    // ── Ikhfa ──────────────────────────────────────────────────────
    if (_hasIkhfa(clean))          return TajweedRule.ikhfa;

    // ── Qalqalah ───────────────────────────────────────────────────
    if (_hasQalqalah(clean))       return TajweedRule.qalqalah;

    // ── Madd (long vowels) ─────────────────────────────────────────
    if (_hasMadd(word))            return TajweedRule.madd;

    // ── Lam shamsiyya (ال + شمسية letter) ─────────────────────────
    if (_hasLamShams(clean))       return TajweedRule.lamShamsiyya;

    return null;
  }

  // ── Detection helpers ──────────────────────────────────────────

  static bool _hasGhunna(String w) {
    // ن or م with shaddah (ّ = U+0651)
    return w.contains('نّ') || w.contains('مّ');
  }

  static bool _hasIqlab(String w) {
    // ن followed by ب in the same word
    return RegExp(r'ن.?ب').hasMatch(w) || w.contains('نب');
  }

  static bool _hasIdgham(String w) {
    // ن followed by one of: ي ر م ل و ن
    return RegExp(r'ن[يرملون]').hasMatch(w);
  }

  static bool _hasIkhfa(String w) {
    // ن followed by ikhfa letters: ت ث ج د ذ ز س ش ص ض ط ظ ف ق ك
    return RegExp(r'ن[تثجدذزسشصضطظفقك]').hasMatch(w);
  }

  static bool _hasQalqalah(String w) {
    // Words ending with a qalqalah letter: ق ط ب ج د
    // Or containing them before a sukoon
    return RegExp(r'[قطبجد][ْ]').hasMatch(w) ||
        (w.isNotEmpty && 'قطبجد'.contains(w[w.length - 1]));
  }

  static bool _hasMadd(String w) {
    // Long vowels: آ (alef madda) or alef + fatha, waw + damma, ya + kasra
    return w.contains('آ') ||
           w.contains('اً') ||
           RegExp(r'[اوي][ًٌٍ]').hasMatch(w) ||
           w.contains('ٰ'); // superscript alef (madd lazim)
  }

  static bool _hasLamShams(String w) {
    // word starts with ال followed by a shamsiyya letter
    const shams = 'تثدذرزسشصضطظلن';
    if (w.startsWith('ال') && w.length > 2) {
      return shams.contains(w[2]);
    }
    return false;
  }

  // Strip tashkeel (Arabic diacritics) for letter-only matching
  static String _stripTashkeel(String s) {
    return s.replaceAll(RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670]'), '');
  }
}

// Tajweed rule categories
enum TajweedRule { ghunna, iqlab, idgham, ikhfa, qalqalah, madd, lamShamsiyya }

// Tajweed color palette (classic standard colors)
class TajweedColors {
  static const ghunna     = Color(0xFF2E7D32);  // dark green
  static const iqlab      = Color(0xFFE91E63);  // pink/magenta
  static const idgham     = Color(0xFFE65100);  // orange
  static const ikhfa      = Color(0xFF00838F);  // teal/cyan
  static const qalqalah   = Color(0xFF1565C0);  // blue
  static const madd       = Color(0xFF6A1B9A);  // purple
  static const lamShams   = Color(0xFF4E342E);  // brown
  static const normal     = Color(0xFF212121);  // near-black

  static Color forRule(TajweedRule rule) {
    switch (rule) {
      case TajweedRule.ghunna:       return ghunna;
      case TajweedRule.iqlab:        return iqlab;
      case TajweedRule.idgham:       return idgham;
      case TajweedRule.ikhfa:        return ikhfa;
      case TajweedRule.qalqalah:     return qalqalah;
      case TajweedRule.madd:         return madd;
      case TajweedRule.lamShamsiyya: return lamShams;
    }
  }

  static String ruleName(TajweedRule rule) {
    switch (rule) {
      case TajweedRule.ghunna:       return 'غنة';
      case TajweedRule.iqlab:        return 'إقلاب';
      case TajweedRule.idgham:       return 'إدغام';
      case TajweedRule.ikhfa:        return 'إخفاء';
      case TajweedRule.qalqalah:     return 'قلقلة';
      case TajweedRule.madd:         return 'مد';
      case TajweedRule.lamShamsiyya: return 'لام شمسية';
    }
  }
}

// ─────────────────────────────────────────────────────────────────────
// DATA MODELS
// ─────────────────────────────────────────────────────────────────────

/// Status of each word during/after recitation
enum WordStatus { pending, active, correct, almostCorrect, wrong, missing }

/// One word on the page with its recitation status
class MushafWord {
  final String text;          // Uthmani text with full tashkeel
  final int    ayahNumber;
  final int    wordIndex;     // 0-based within ayah
  final bool   isAyahEnd;     // true for the last word (has ayah marker)
  final WordStatus status;
  final double confidence;

  const MushafWord({
    required this.text,
    required this.ayahNumber,
    required this.wordIndex,
    this.isAyahEnd    = false,
    this.status       = WordStatus.pending,
    this.confidence   = 0.0,
  });

  MushafWord copyWith({WordStatus? status, double? confidence}) => MushafWord(
    text:       text,
    ayahNumber: ayahNumber,
    wordIndex:  wordIndex,
    isAyahEnd:  isAyahEnd,
    status:     status ?? this.status,
    confidence: confidence ?? this.confidence,
  );
}

/// A line of words on the mushaf page
class MushafLine {
  final List<MushafWord> words;
  final bool isBismillah;
  final bool isSurahHeader;
  final String? surahName;

  const MushafLine({
    required this.words,
    this.isBismillah   = false,
    this.isSurahHeader = false,
    this.surahName,
  });
}

// ─────────────────────────────────────────────────────────────────────
// MAIN WIDGET
// ─────────────────────────────────────────────────────────────────────

class MushafPageWidget extends StatelessWidget {
  final List<MushafWord> words;          // all words to display
  final String  surahName;               // e.g. "سُورَةُ الفَاتِحَة"
  final String  surahNameEn;
  final int     surahNumber;
  final int     pageNumber;
  final int     juzNumber;
  final bool    showBismillah;           // false for Al-Tawbah (9)
  final int     currentWordIndex;        // highlighted/active word index
  final bool    isReciting;
  final bool    tajweedEnabled;          // show tajweed color coding
  final VoidCallback?       onWordTap;
  final Function(int)?      onAyahTap;

  const MushafPageWidget({
    super.key,
    required this.words,
    required this.surahName,
    required this.surahNameEn,
    required this.surahNumber,
    this.pageNumber     = 1,
    this.juzNumber      = 1,
    this.showBismillah  = true,
    this.currentWordIndex = -1,
    this.isReciting     = false,
    this.tajweedEnabled = false,
    this.onWordTap,
    this.onAyahTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? MushafColors.darkBackground : MushafColors.pageBackground;
    final borderColor = isDark ? MushafColors.darkBorder : MushafColors.borderGold;

    return Container(
      // ── Outer shadow (book effect) ────────────────────────────────
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.4 : 0.2),
            blurRadius: 12,
            offset: const Offset(2, 4),
          ),
          BoxShadow(
            color: MushafColors.pageShadow.withOpacity(0.5),
            blurRadius: 6,
            offset: const Offset(-1, 0),
          ),
        ],
      ),
      child: _MushaflBorderPainter(
        borderColor: borderColor,
        bgColor: bgColor,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Page top: Juz + Surah info ──────────────────────
              _buildPageHeader(isDark),
              const SizedBox(height: 10),

              // ── Surah name banner ────────────────────────────────
              _buildSurahBanner(isDark),
              const SizedBox(height: 8),

              // ── Bismillah ────────────────────────────────────────
              if (showBismillah && surahNumber != 1) ...[
                _buildBismillah(isDark),
                const SizedBox(height: 8),
              ],

              // ── Quran text ───────────────────────────────────────
              Directionality(
                textDirection: TextDirection.rtl,
                child: _buildWordFlow(),
              ),

              const SizedBox(height: 10),
              // ── Footer ───────────────────────────────────────────
              _buildPageFooter(isDark),
            ],
          ),
        ),
      ),
    );
  }

  // ── Page top header (Juz badge + Page number) ─────────────────────
  Widget _buildPageHeader(bool isDark) {
    final textColor = isDark ? MushafColors.darkText : MushafColors.textLight;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Juz badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              border: Border.all(color: MushafColors.borderGold.withOpacity(0.6)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'الجزء $juzNumber',
              style: TextStyle(
                fontFamily: 'Amiri',
                fontSize: 11,
                color: textColor,
              ),
            ),
          ),
          // Page number (Arabic numeral style)
          Text(
            _toArabicNumerals(pageNumber),
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 14,
              color: textColor,
            ),
          ),
          // Hizb marker placeholder
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              border: Border.all(color: MushafColors.borderGold.withOpacity(0.6)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              surahNameEn.length > 12 ? surahNameEn.substring(0, 12) : surahNameEn,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 9,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Surah name banner ─────────────────────────────────────────────
  Widget _buildSurahBanner(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      decoration: BoxDecoration(
        // Authentic mushaf surah header: gold border + light background
        color: isDark
            ? MushafColors.headerGreenDark.withOpacity(0.3)
            : const Color(0xFFFFF8E7),
        border: Border.all(
          color: MushafColors.borderGold,
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: MushafColors.borderGold.withOpacity(0.2),
            blurRadius: 4,
          ),
        ],
      ),
      child: Column(
        children: [
          // Decorative top ornament
          _buildOrnament(),
          const SizedBox(height: 4),
          Text(
            surahName,
            textAlign: TextAlign.center,
            style: MushafText.surahName.copyWith(
              color: isDark ? MushafColors.ornamentGold : MushafColors.headerGreen,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 2),
          // Bottom ornament
          _buildOrnament(),
        ],
      ),
    );
  }

  // ── Bismillah ─────────────────────────────────────────────────────
  Widget _buildBismillah(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        style: MushafText.basmala.copyWith(
          color: isDark ? MushafColors.darkText : MushafColors.textPrimary,
          fontSize: 22,
        ),
      ),
    );
  }

  // ── Word flow — the main Quran text ──────────────────────────────
  Widget _buildWordFlow() {
    // Use Wrap for natural RTL flow — words wrap naturally like mushaf
    return Wrap(
      textDirection: TextDirection.rtl,
      alignment:     WrapAlignment.start,
      runAlignment:  WrapAlignment.start,
      spacing:       4,
      runSpacing:    6,
      children: words.asMap().entries.map((entry) {
        final idx  = entry.key;
        final word = entry.value;
        return _buildWord(word, idx);
      }).toList(),
    );
  }

  // ── Individual word chip ──────────────────────────────────────────
  Widget _buildWord(MushafWord word, int globalIndex) {
    final isActive = globalIndex == currentWordIndex;

    // Determine color based on status
    Color textColor;
    Color? bgColor;
    Color? underlineColor;

    switch (word.status) {
      case WordStatus.correct:
        textColor      = MushafColors.wordCorrect;
        bgColor        = MushafColors.wordCorrect.withOpacity(0.08);
        underlineColor = MushafColors.wordCorrect;
        break;
      case WordStatus.almostCorrect:
        textColor      = MushafColors.wordAlmost;
        bgColor        = MushafColors.wordAlmost.withOpacity(0.1);
        underlineColor = MushafColors.wordAlmost;
        break;
      case WordStatus.wrong:
        textColor      = MushafColors.wordWrong;
        bgColor        = MushafColors.wordWrong.withOpacity(0.08);
        underlineColor = MushafColors.wordWrong;
        break;
      case WordStatus.missing:
        textColor      = MushafColors.wordMissing;
        bgColor        = MushafColors.wordMissing.withOpacity(0.06);
        break;
      case WordStatus.active:
        textColor      = MushafColors.wordActive;
        bgColor        = MushafColors.wordActive.withOpacity(0.12);
        underlineColor = MushafColors.wordActive;
        break;
      case WordStatus.pending:
        // When pending and tajweed is enabled, apply tajweed coloring
        if (tajweedEnabled) {
          final rule = TajweedEngine.classify(word.text);
          if (rule != null) {
            textColor = TajweedColors.forRule(rule);
          } else {
            textColor = MushafColors.textPrimary;
          }
        } else {
          textColor = MushafColors.textPrimary;
        }
        break;
    }

    // If currently active word (being spoken), override
    if (isActive && isReciting) {
      bgColor        = MushafColors.wordActive.withOpacity(0.15);
      underlineColor = MushafColors.wordActive;
    }

    Widget wordWidget = Text(
      word.text,
      textDirection: TextDirection.rtl,
      style: MushafText.quranLarge.copyWith(
        color: textColor,
        decoration: underlineColor != null ? TextDecoration.underline : null,
        decorationColor: underlineColor,
        decorationThickness: 2.5,
        // Active word pulses slightly larger
        fontSize: isActive ? 28 : 26,
      ),
    );

    // Wrap in GestureDetector if tappable
    if (onWordTap != null || word.isAyahEnd) {
      wordWidget = GestureDetector(
        onTap: () {
          if (word.isAyahEnd && onAyahTap != null) {
            onAyahTap!(word.ayahNumber);
          } else {
            onWordTap?.call();
          }
        },
        child: wordWidget,
      );
    }

    // Wrap in background container when has bg
    if (bgColor != null) {
      wordWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(4),
        ),
        child: wordWidget,
      );
    }

    // Append ayah number marker
    if (word.isAyahEnd) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          wordWidget,
          const SizedBox(width: 2),
          _buildAyahMarker(word.ayahNumber),
          const SizedBox(width: 2),
        ],
      );
    }

    return wordWidget;
  }

  // ── Ayah number marker (◌ with number) ───────────────────────────
  Widget _buildAyahMarker(int number) {
    return SizedBox(
      width: 32,
      height: 32,
      child: CustomPaint(
        painter: _AyahMarkerPainter(
          number: number,
          color: MushafColors.borderGold,
        ),
      ),
    );
  }

  // ── Footer ────────────────────────────────────────────────────────
  Widget _buildPageFooter(bool isDark) {
    final textColor = isDark ? MushafColors.darkText : MushafColors.textLight;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            surahName,
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 11,
              color: textColor,
            ),
          ),
          // Center ornament
          Text(
            '❖',
            style: TextStyle(
              fontSize: 10,
              color: MushafColors.borderGold.withOpacity(0.7),
            ),
          ),
          Text(
            'ص ${_toArabicNumerals(pageNumber)}',
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 11,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  // ── Small decorative ornament (✦ ✦ ✦ style) ─────────────────────
  Widget _buildOrnament() {
    return Text(
      '﴿ ✦ ﴾',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        color: MushafColors.borderGold.withOpacity(0.8),
        letterSpacing: 4,
      ),
    );
  }

  // ── Utility: Arabic numerals ──────────────────────────────────────
  String _toArabicNumerals(int n) {
    const arabic = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c);
      return d != null ? arabic[d] : c;
    }).join();
  }
}

// ─────────────────────────────────────────────────────────────────────
// CUSTOM PAINTER — Double gold border (outer thick + inner thin)
// ─────────────────────────────────────────────────────────────────────
class _MushaflBorderPainter extends StatelessWidget {
  final Color borderColor;
  final Color bgColor;
  final Widget child;

  const _MushaflBorderPainter({
    required this.borderColor,
    required this.bgColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BorderPainter(borderColor: borderColor, bgColor: bgColor),
      child: Padding(
        padding: const EdgeInsets.all(12),  // inner padding inside border
        child: child,
      ),
    );
  }
}

class _BorderPainter extends CustomPainter {
  final Color borderColor;
  final Color bgColor;

  _BorderPainter({required this.borderColor, required this.bgColor});

  @override
  void paint(Canvas canvas, Size size) {
    // ── Fill background ──────────────────────────────────────────
    final bgPaint = Paint()
      ..color = bgColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(Offset.zero & size, bgPaint);

    // ── Outer thick border (4px) ─────────────────────────────────
    final outerPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke;
    const outerInset = 3.0;
    canvas.drawRect(
      Rect.fromLTRB(outerInset, outerInset, size.width - outerInset, size.height - outerInset),
      outerPaint,
    );

    // ── Corner ornament squares ──────────────────────────────────
    final cornerPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.fill;
    const cSize = 6.0;
    const ci = outerInset - cSize / 2;
    // Four corners
    for (final pos in [
      Offset(ci, ci),
      Offset(size.width - ci - cSize, ci),
      Offset(ci, size.height - ci - cSize),
      Offset(size.width - ci - cSize, size.height - ci - cSize),
    ]) {
      canvas.drawRect(pos & const Size(cSize, cSize), cornerPaint);
    }

    // ── Inner thin border (1.5px) ────────────────────────────────
    final innerPaint = Paint()
      ..color = borderColor.withOpacity(0.55)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    const innerInset = 8.0;
    canvas.drawRect(
      Rect.fromLTRB(innerInset, innerInset, size.width - innerInset, size.height - innerInset),
      innerPaint,
    );
  }

  @override
  bool shouldRepaint(_BorderPainter old) =>
      old.borderColor != borderColor || old.bgColor != bgColor;
}

// ─────────────────────────────────────────────────────────────────────
// CUSTOM PAINTER — Ayah number marker (traditional ◌ flower style)
// ─────────────────────────────────────────────────────────────────────
class _AyahMarkerPainter extends CustomPainter {
  final int   number;
  final Color color;

  _AyahMarkerPainter({required this.number, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;
    final r  = (size.width.clamp(size.height, size.width)) / 2 - 1;

    // Outer circle ring
    final ringPaint = Paint()
      ..color      = color
      ..strokeWidth = 1.2
      ..style       = PaintingStyle.stroke;
    canvas.drawCircle(Offset(cx, cy), r, ringPaint);

    // Small decorative dots at N/S/E/W
    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (int i = 0; i < 8; i++) {
      final angle = (i * 45) * 3.14159 / 180;
      final dx = cx + (r + 0) * cos(angle);
      final dy = cy + (r + 0) * sin(angle);
      canvas.drawCircle(Offset(dx, dy), 1.0, dotPaint);
    }

    // Arabic number text inside
    final arabicNum = _toArabicNumerals(number);
    final tp = TextPainter(
      text: TextSpan(
        text: arabicNum,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: size.width * 0.42,
          color: color,
          fontWeight: FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    tp.paint(
      canvas,
      Offset(cx - tp.width / 2, cy - tp.height / 2),
    );
  }

  double cos(double a) => _cos(a);
  double sin(double a) => _sin(a);
  double _cos(double a) {
    // simple implementation
    double x = a;
    double result = 1;
    double term   = 1;
    for (int i = 1; i <= 10; i++) {
      term *= -x * x / (2 * i * (2 * i - 1));
      result += term;
    }
    return result;
  }
  double _sin(double a) {
    double x = a;
    double result = x;
    double term   = x;
    for (int i = 1; i <= 10; i++) {
      term *= -x * x / ((2 * i) * (2 * i + 1));
      result += term;
    }
    return result;
  }

  String _toArabicNumerals(int n) {
    const arabic = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c);
      return d != null ? arabic[d] : c;
    }).join();
  }

  @override
  bool shouldRepaint(_AyahMarkerPainter old) => old.number != number || old.color != color;
}
