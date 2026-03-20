// ═══════════════════════════════════════════════════════════════════
// SURAH LIST SCREEN — قائمة سور القرآن الكريم
// ═══════════════════════════════════════════════════════════════════
// Features:
//  • Full list of 114 surahs with Mushaf style
//  • Juz dividers
//  • Surah type (Meccan/Medinan) badge
//  • Surah number in Arabic numerals
//  • Search filter
//  • Tap → open in Mushaf reader
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import 'mushaf_reader_screen.dart';
import 'recitation_screen.dart';

class SurahListScreen extends StatefulWidget {
  const SurahListScreen({super.key});

  @override
  State<SurahListScreen> createState() => _SurahListScreenState();
}

class _SurahListScreenState extends State<SurahListScreen> {
  List<SurahInfo> _surahs   = [];
  List<SurahInfo> _filtered = [];
  bool _loading             = true;
  String _query             = '';

  @override
  void initState() {
    super.initState();
    _loadSurahs();
  }

  Future<void> _loadSurahs() async {
    try {
      final list = await apiV2.getSurahs();
      if (!mounted) return;
      setState(() {
        _surahs   = list;
        _filtered = list;
        _loading  = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _filter(String q) {
    setState(() {
      _query = q;
      _filtered = q.isEmpty
          ? _surahs
          : _surahs.where((s) =>
              s.name.contains(q) ||
              s.nameEn.toLowerCase().contains(q.toLowerCase()) ||
              '${s.number}' == q).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      body: CustomScrollView(
        slivers: [
          // ── AppBar ──────────────────────────────────────────────
          SliverAppBar(
            pinned: true,
            floating: false,
            backgroundColor: MushafColors.headerGreenDark,
            foregroundColor: Colors.white,
            expandedHeight: 100,
            flexibleSpace: FlexibleSpaceBar(
              centerTitle: true,
              title: const Text(
                'سور القرآن الكريم',
                style: TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end:   Alignment.bottomCenter,
                    colors: [
                      MushafColors.headerGreenDark,
                      MushafColors.headerGreen,
                    ],
                  ),
                ),
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Container(
                color: MushafColors.headerGreenDark,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    color: Colors.white,
                  ),
                  cursorColor: MushafColors.ornamentGold,
                  decoration: InputDecoration(
                    hintText: 'ابحث عن سورة...',
                    hintTextDirection: TextDirection.rtl,
                    hintStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      color: Colors.white54,
                    ),
                    filled: true,
                    fillColor: Colors.white12,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded,
                        color: Colors.white54, size: 20),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    isDense: true,
                  ),
                  onChanged: _filter,
                ),
              ),
            ),
          ),

          // ── Content ─────────────────────────────────────────────
          if (_loading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
                ),
              ),
            )
          else if (_filtered.isEmpty)
            SliverFillRemaining(
              child: Center(
                child: Text(
                  'لم يُعثر على سورة',
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 22,
                    color: MushafColors.textLight,
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (ctx, i) => _buildSurahTile(_filtered[i]),
                childCount: _filtered.length,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSurahTile(SurahInfo s) {
    final isMeccan = s.revelationType.toLowerCase() == 'meccan' ||
                     s.revelationType == 'مكية';

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => MushafReaderScreen(
            initialSurah: s.number,
            initialAyah:  1,
            initialPage:  s.page,
          ),
        ));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: MushafColors.pageShadow,
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            // Number badge
            SizedBox(
              width: 40,
              height: 40,
              child: CustomPaint(
                painter: _SurahNumberBadge(number: s.number),
              ),
            ),
            const SizedBox(width: 14),

            // Surah info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    s.name,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                      fontFamily: 'Scheherazade',
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: MushafColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        '${s.ayahCount} آية',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: MushafColors.textLight,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: isMeccan
                              ? MushafColors.accentGoldBg
                              : MushafColors.headerGreen.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isMeccan
                                ? MushafColors.borderGold.withOpacity(0.5)
                                : MushafColors.headerGreen.withOpacity(0.3),
                          ),
                        ),
                        child: Text(
                          isMeccan ? 'مكية' : 'مدنية',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 9,
                            color: isMeccan
                                ? MushafColors.borderGold
                                : MushafColors.headerGreen,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // Action buttons
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Read
                _smallBtn(
                  icon: Icons.menu_book_rounded,
                  color: MushafColors.headerGreen,
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => MushafReaderScreen(
                      initialSurah: s.number,
                      initialAyah:  1,
                      initialPage:  s.page,
                    ),
                  )),
                ),
                const SizedBox(height: 4),
                // Recite
                _smallBtn(
                  icon: Icons.mic_rounded,
                  color: const Color(0xFF1565C0),
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => RecitationScreen(
                      surahNumber: s.number,
                      ayahNumber:  1,
                    ),
                  )),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _smallBtn({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32, height: 32,
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          shape: BoxShape.circle,
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Icon(icon, size: 14, color: color),
      ),
    );
  }

  String _toArabic(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }
}

// ─────────────────────────────────────────────────────────────────────
// SURAH NUMBER BADGE PAINTER
// ─────────────────────────────────────────────────────────────────────
class _SurahNumberBadge extends CustomPainter {
  final int number;
  _SurahNumberBadge({required this.number});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = size.width / 2 - 1;

    // Draw outer diamond
    final path = Path();
    path.moveTo(cx, cy - r);
    path.lineTo(cx + r * 0.7, cy);
    path.lineTo(cx, cy + r);
    path.lineTo(cx - r * 0.7, cy);
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = MushafColors.accentGoldBg
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = MushafColors.borderGold.withOpacity(0.6)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );

    // Number
    final tp = TextPainter(
      text: TextSpan(
        text: _toAr(number),
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: MushafColors.borderGold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
  }

  String _toAr(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }

  @override
  bool shouldRepaint(_SurahNumberBadge old) => old.number != number;
}
