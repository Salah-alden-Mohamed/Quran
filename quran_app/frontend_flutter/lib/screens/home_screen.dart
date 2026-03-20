// ═══════════════════════════════════════════════════════════════════
// HOME SCREEN — Mushaf Al-Madinah Style Dashboard
// ═══════════════════════════════════════════════════════════════════
// Design: Authentic mushaf cream background, ornate gold accents,
// Islamic geometric patterns, dark green header like Madinah binding
// ═══════════════════════════════════════════════════════════════════

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import 'surah_list_screen.dart';
import 'mushaf_reader_screen.dart';
import 'recitation_screen.dart';
import 'memorization_screen.dart';
import 'progress_screen.dart';
import 'search_screen.dart';
import '../services/api_service_v2.dart';
import '../services/quran_audio_service.dart';
import '../widgets/audio_player_widget.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;

  final _screens = const [
    _HomeTab(),
    SurahListScreen(),
    SearchScreen(),
    ProgressScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    // Force status bar white icons (light app bar)
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor:          Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ));

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: _screens,
            ),
          ),
          // Mini audio player (shows when audio is active)
          const QuranMiniPlayer(),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: BottomNavigationBar(
        currentIndex:    _currentIndex,
        onTap:           (i) => setState(() => _currentIndex = i),
        selectedItemColor:   MushafColors.headerGreen,
        unselectedItemColor: MushafColors.textLight,
        backgroundColor:     MushafColors.pageBackground,
        selectedLabelStyle:  const TextStyle(fontFamily: 'Cairo', fontSize: 11, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 10),
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'الرئيسية'),
          BottomNavigationBarItem(icon: Icon(Icons.menu_book_outlined), activeIcon: Icon(Icons.menu_book), label: 'القرآن'),
          BottomNavigationBarItem(icon: Icon(Icons.search_rounded), activeIcon: Icon(Icons.search), label: 'بحث'),
          BottomNavigationBarItem(icon: Icon(Icons.bar_chart_outlined), activeIcon: Icon(Icons.bar_chart), label: 'تقدمي'),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// HOME TAB
// ─────────────────────────────────────────────────────────────────────
class _HomeTab extends StatefulWidget {
  const _HomeTab();

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  String _lastSurahName  = 'الفاتحة';
  int    _lastSurah      = 1;
  int    _lastAyah       = 1;
  double _todayAccuracy  = 0;
  int    _totalAttempts  = 0;
  bool   _loading        = true;

  @override
  void initState() {
    super.initState();
    _loadLastPosition();
  }

  Future<void> _loadLastPosition() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _lastSurah      = prefs.getInt('last_surah') ?? 1;
      _lastAyah       = prefs.getInt('last_ayah') ?? 1;
      _lastSurahName  = prefs.getString('last_surah_name') ?? 'الفاتحة';
      _todayAccuracy  = prefs.getDouble('today_accuracy') ?? 0;
      _totalAttempts  = prefs.getInt('total_attempts') ?? 0;
      _loading        = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      body: CustomScrollView(
        slivers: [
          // ── Hero AppBar ─────────────────────────────────────────
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            stretch: true,
            backgroundColor: MushafColors.headerGreenDark,
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [StretchMode.zoomBackground],
              background: _buildHeroBackground(),
              titlePadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'مصحف القرآن الذكي',
                    style: TextStyle(
                      fontFamily: 'Scheherazade',
                      fontSize: 18,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),

          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // ── Bismillah card ──────────────────────────────
                _buildBismillahCard(),
                const SizedBox(height: 20),

                // ── Continue Reading ────────────────────────────
                _buildContinueCard(),
                const SizedBox(height: 20),

                // ── Features grid ───────────────────────────────
                _buildSectionTitle('الميزات'),
                const SizedBox(height: 12),
                _buildFeaturesGrid(),
                const SizedBox(height: 20),

                // ── Quick start — Al-Fatiha ─────────────────────
                _buildSectionTitle('ابدأ مع الفاتحة'),
                const SizedBox(height: 12),
                _buildFatihaCard(),
                const SizedBox(height: 20),

                // ── Stats row ───────────────────────────────────
                _buildStatsRow(),
                const SizedBox(height: 24),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  // ── Hero background ─────────────────────────────────────────────
  Widget _buildHeroBackground() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end:   Alignment.bottomCenter,
          colors: [
            MushafColors.headerGreenDark,
            Color(0xFF1A5C3A),
            Color(0xFF0F4029),
          ],
        ),
      ),
      child: Stack(
        children: [
          // Islamic geometric pattern overlay
          Positioned.fill(
            child: CustomPaint(painter: _IslamicPatternPainter()),
          ),
          // Center content
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 24),
                // Large Bismillah symbol
                const Text(
                  '﷽',
                  style: TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 52,
                    color: MushafColors.ornamentGold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${apiV2.totalSurahsCached} سورة  •  ${apiV2.totalAyahsCached} آية',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Bismillah card ──────────────────────────────────────────────
  Widget _buildBismillahCard() {
    return _MushafCard(
      child: Column(
        children: [
          _buildOrnamentRow(),
          const SizedBox(height: 8),
          const Text(
            'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 26,
              height: 1.8,
              color: MushafColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _buildOrnamentRow(),
        ],
      ),
    );
  }

  // ── Continue reading card ───────────────────────────────────────
  Widget _buildContinueCard() {
    return _MushafCard(
      onTap: () => Navigator.push(context, MaterialPageRoute(
        builder: (_) => RecitationScreen(
          surahNumber: _lastSurah,
          ayahNumber:  _lastAyah,
        ),
      )),
      child: Row(
        children: [
          // Green circle with mic icon
          Container(
            width: 52, height: 52,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: MushafColors.headerGreen,
            ),
            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'تابع التلاوة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: MushafColors.textLight,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'سورة $_lastSurahName — آية $_lastAyah',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: MushafColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_back_ios_rounded, size: 14, color: MushafColors.textLight),
        ],
      ),
    );
  }

  // ── Features grid ───────────────────────────────────────────────
  Widget _buildFeaturesGrid() {
    final features = [
      _FeatureItem(
        icon:  Icons.menu_book_rounded,
        label: 'قارئ المصحف',
        sub:   'بتصميم مصحف المدينة',
        color: MushafColors.headerGreen,
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => const MushafReaderScreen())),
      ),
      _FeatureItem(
        icon:  Icons.mic_rounded,
        label: 'التلاوة الذكية',
        sub:   'تقييم فوري بالذكاء الاصطناعي',
        color: const Color(0xFF1565C0),
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => RecitationScreen(surahNumber: _lastSurah, ayahNumber: _lastAyah))),
      ),
      _FeatureItem(
        icon:  Icons.psychology_rounded,
        label: 'الحفظ',
        sub:   'تدرب كلمة بكلمة',
        color: const Color(0xFF6A1B9A),
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => MemorizationScreen(
                surahNumber: _lastSurah, ayahStart: _lastAyah, ayahEnd: _lastAyah + 4))),
      ),
      _FeatureItem(
        icon:  Icons.insights_rounded,
        label: 'إحصائياتي',
        sub:   'تتبع تقدمك اليومي',
        color: const Color(0xFFE65100),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProgressScreen())),
      ),
    ];

    return GridView.count(
      crossAxisCount:   2,
      shrinkWrap:       true,
      physics:          const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing:  12,
      childAspectRatio: 1.25,
      children: features.map((f) => _buildFeatureCard(f)).toList(),
    );
  }

  Widget _buildFeatureCard(_FeatureItem f) {
    return GestureDetector(
      onTap: f.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end:   Alignment.bottomRight,
            colors: [f.color, f.color.withOpacity(0.7)],
          ),
          boxShadow: [
            BoxShadow(
              color: f.color.withOpacity(0.25),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
          // Gold border on cards
          border: Border.all(
            color: MushafColors.ornamentGold.withOpacity(0.3),
            width: 0.8,
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(f.icon, color: Colors.white.withOpacity(0.9), size: 32),
            const SizedBox(height: 8),
            Text(
              f.label,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: 'Scheherazade',
                fontSize: 17,
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              f.sub,
              textAlign: TextAlign.right,
              maxLines: 2,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 9,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Al-Fatiha quick start ───────────────────────────────────────
  Widget _buildFatihaCard() {
    return _MushafCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Text(
            'سورة الفاتحة',
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: MushafColors.headerGreen,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '٧ آيات  •  مكية  •  الجزء الأول',
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              color: MushafColors.textLight,
            ),
          ),
          const Divider(height: 20),
          ...List.generate(7, (i) {
            final ay = i + 1;
            return InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => RecitationScreen(surahNumber: 1, ayahNumber: ay),
              )),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Play button
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: MushafColors.headerGreen.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.mic_rounded,
                          size: 16, color: MushafColors.headerGreen),
                    ),
                    // Ayah text
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          _fatihaAyahs[i],
                          textAlign: TextAlign.right,
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(
                            fontFamily: 'Scheherazade',
                            fontSize: 17,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ),
                    // Ayah number badge
                    Container(
                      width: 28, height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: MushafColors.borderGold),
                      ),
                      child: Center(
                        child: Text(
                          _toArabicNum(ay),
                          style: const TextStyle(
                            fontFamily: 'Scheherazade',
                            fontSize: 12,
                            color: MushafColors.borderGold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // ── Stats row ───────────────────────────────────────────────────
  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(child: _buildStatBox(
          icon: Icons.check_circle_outline,
          value: '$_totalAttempts',
          label: 'إجمالي التلاوات',
          color: MushafColors.wordCorrect,
        )),
        const SizedBox(width: 12),
        Expanded(child: _buildStatBox(
          icon: Icons.trending_up,
          value: _todayAccuracy > 0 ? '${_todayAccuracy.toStringAsFixed(0)}%' : '—',
          label: 'متوسط الدقة اليوم',
          color: MushafColors.headerGreen,
        )),
        const SizedBox(width: 12),
        Expanded(child: _buildStatBox(
          icon: Icons.local_fire_department_outlined,
          value: '0',
          label: 'أيام متتالية',
          color: MushafColors.wordAlmost,
        )),
      ],
    );
  }

  Widget _buildStatBox({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: color,
              )),
          const SizedBox(height: 2),
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 9,
                color: MushafColors.textLight,
              )),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Row(
      children: [
        Expanded(child: Divider(color: MushafColors.borderGold.withOpacity(0.4))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            title,
            style: const TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 16,
              color: MushafColors.headerGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Expanded(child: Divider(color: MushafColors.borderGold.withOpacity(0.4))),
      ],
    );
  }

  Widget _buildOrnamentRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: const [
        Text('﴿ ', style: TextStyle(fontSize: 14, color: MushafColors.borderGold)),
        Text('✦', style: TextStyle(fontSize: 10, color: MushafColors.ornamentGold)),
        Text(' ✦', style: TextStyle(fontSize: 8,  color: MushafColors.borderGold)),
        Text(' ✦', style: TextStyle(fontSize: 10, color: MushafColors.ornamentGold)),
        Text(' ﴾', style: TextStyle(fontSize: 14, color: MushafColors.borderGold)),
      ],
    );
  }

  String _toArabicNum(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }

  static const _fatihaAyahs = [
    'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
    'ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ',
    'ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
    'مَٰلِكِ يَوْمِ ٱلدِّينِ',
    'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ',
    'ٱهْدِنَا ٱلصِّرَٰطَ ٱلْمُسْتَقِيمَ',
    'صِرَٰطَ ٱلَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ ٱلْمَغْضُوبِ عَلَيْهِمْ وَلَا ٱلضَّآلِّينَ',
  ];
}

// ─────────────────────────────────────────────────────────────────────
// REUSABLE WIDGETS
// ─────────────────────────────────────────────────────────────────────

class _MushafCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _MushafCard({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: MushafColors.pageBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: MushafColors.borderGold.withOpacity(0.4),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: MushafColors.pageShadow.withOpacity(0.6),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _FeatureItem {
  final IconData icon;
  final String label;
  final String sub;
  final Color color;
  final VoidCallback onTap;

  const _FeatureItem({
    required this.icon,
    required this.label,
    required this.sub,
    required this.color,
    required this.onTap,
  });
}

// ─────────────────────────────────────────────────────────────────────
// ISLAMIC GEOMETRIC PATTERN PAINTER (background decoration)
// ─────────────────────────────────────────────────────────────────────
class _IslamicPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.04)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    // Draw 8-pointed star pattern (simplified)
    const spacing = 60.0;
    for (double x = 0; x < size.width + spacing; x += spacing) {
      for (double y = 0; y < size.height + spacing; y += spacing) {
        _drawStar(canvas, paint, Offset(x, y), 20);
      }
    }
  }

  void _drawStar(Canvas canvas, Paint paint, Offset center, double r) {
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final outer = i * math.pi / 4;
      final inner = outer + math.pi / 8;
      final p1 = Offset(center.dx + r * math.cos(outer), center.dy + r * math.sin(outer));
      final p2 = Offset(center.dx + (r * 0.4) * math.cos(inner), center.dy + (r * 0.4) * math.sin(inner));
      if (i == 0) {
        path.moveTo(p1.dx, p1.dy);
      } else {
        path.lineTo(p1.dx, p1.dy);
      }
      path.lineTo(p2.dx, p2.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_IslamicPatternPainter _) => false;
}
