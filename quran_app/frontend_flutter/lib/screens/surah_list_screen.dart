// ═══════════════════════════════════════════════════════════════════
// SURAH LIST SCREEN v2 — فهرس سور القرآن الكريم
// ═══════════════════════════════════════════════════════════════════
// Authentic Mushaf Al-Madinah style index screen:
//  • Two tabs: Surahs (السور) + Juz (الأجزاء)
//  • Surah tab: full list with diamond number badges, type badges
//  • Juz tab: 30 juz sections, each expandable, showing surahs inside
//  • Cream/gold color scheme matching the printed Mushaf
//  • Tap → open in Mushaf reader at correct page
// ═══════════════════════════════════════════════════════════════════

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import 'mushaf_reader_screen.dart';
import 'recitation_screen.dart';

// ─────────────────────────────────────────────────────────────────────
// JUZ METADATA
// ─────────────────────────────────────────────────────────────────────

// Starting pages of each juz (standard Hafs/Madinah mushaf)
const List<int> kJuzStartPages = [
  1,   22,  42,  62,  82,  102, 121, 142, 162, 182,
  201, 221, 242, 262, 282, 302, 322, 342, 362, 382,
  402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
];

const List<String> kJuzNames = [
  'الجزء الأول',          'الجزء الثاني',          'الجزء الثالث',
  'الجزء الرابع',          'الجزء الخامس',          'الجزء السادس',
  'الجزء السابع',          'الجزء الثامن',          'الجزء التاسع',
  'الجزء العاشر',          'الجزء الحادي عشر',      'الجزء الثاني عشر',
  'الجزء الثالث عشر',      'الجزء الرابع عشر',      'الجزء الخامس عشر',
  'الجزء السادس عشر',      'الجزء السابع عشر',      'الجزء الثامن عشر',
  'الجزء التاسع عشر',      'الجزء العشرون',          'الجزء الحادي والعشرون',
  'الجزء الثاني والعشرون', 'الجزء الثالث والعشرون',  'الجزء الرابع والعشرون',
  'الجزء الخامس والعشرون', 'الجزء السادس والعشرون',  'الجزء السابع والعشرون',
  'الجزء الثامن والعشرون', 'الجزء التاسع والعشرون',  'الجزء الثلاثون',
];

// Starting Surah of each juz (Arabic name displayed in juz header)
const List<String> kJuzStartSurahNames = [
  'سورة الفاتحة', 'سورة البقرة (٢٥٢)', 'سورة البقرة (٢٥٣)',
  'سورة آل عمران', 'سورة النساء', 'سورة النساء (١٤٨)',
  'سورة المائدة', 'سورة الأنعام', 'سورة الأعراف',
  'سورة الأنفال', 'سورة التوبة', 'سورة هود',
  'سورة يوسف', 'سورة الحجر', 'سورة الإسراء',
  'سورة الكهف', 'سورة الأنبياء', 'سورة المؤمنون',
  'سورة الفرقان', 'سورة النمل', 'سورة العنكبوت',
  'سورة الأحزاب', 'سورة يس', 'سورة الزمر',
  'سورة فصلت', 'سورة الأحقاف', 'سورة الذاريات',
  'سورة المجادلة', 'سورة الملك', 'سورة النبأ',
];

// ─────────────────────────────────────────────────────────────────────
// SURAH LIST SCREEN
// ─────────────────────────────────────────────────────────────────────
class SurahListScreen extends StatefulWidget {
  const SurahListScreen({super.key});

  @override
  State<SurahListScreen> createState() => _SurahListScreenState();
}

class _SurahListScreenState extends State<SurahListScreen>
    with SingleTickerProviderStateMixin {

  late TabController _tabCtrl;

  List<SurahInfo> _surahs   = [];
  List<SurahInfo> _filtered = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadSurahs();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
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
      _query    = q;
      _filtered = q.isEmpty
          ? _surahs
          : _surahs.where((s) =>
              s.name.contains(q) ||
              s.nameEn.toLowerCase().contains(q.toLowerCase()) ||
              '${s.number}' == q).toList();
    });
  }

  void _openMushaf(int surahNum, int page) {
    HapticFeedback.selectionClick();
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => MushafReaderScreen(
        initialSurah: surahNum,
        initialAyah:  1,
        initialPage:  page,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      body: CustomScrollView(
        slivers: [
          // ── Sticky App Bar ──────────────────────────────────────
          SliverAppBar(
            pinned:          true,
            floating:        false,
            backgroundColor: MushafColors.headerGreenDark,
            foregroundColor: Colors.white,
            expandedHeight:  110,
            elevation:       0,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.only(bottom: 56, left: 16, right: 16),
              centerTitle:  true,
              title: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Ornamental top line
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('❁', style: TextStyle(
                          color: MushafColors.ornamentGold.withOpacity(0.8),
                          fontSize: 9)),
                      const SizedBox(width: 8),
                      const Text(
                        'فهرس القرآن الكريم',
                        style: TextStyle(
                          fontFamily: 'Scheherazade',
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('❁', style: TextStyle(
                          color: MushafColors.ornamentGold.withOpacity(0.8),
                          fontSize: 9)),
                    ],
                  ),
                ],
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
                child: Stack(
                  children: [
                    // Subtle geometric pattern overlay
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _IslamicPatternPainter(),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Tab bar ───────────────────────────────────────────
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(44),
              child: Container(
                color: MushafColors.headerGreenDark,
                child: TabBar(
                  controller: _tabCtrl,
                  indicatorColor: MushafColors.ornamentGold,
                  indicatorWeight: 2.5,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white54,
                  labelStyle: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 16,
                  ),
                  tabs: const [
                    Tab(text: 'السور'),
                    Tab(text: 'الأجزاء'),
                  ],
                ),
              ),
            ),
          ),

          // ── Tab views in sliver ──────────────────────────────────
          SliverFillRemaining(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _SurahsTab(
                  surahs:   _surahs,
                  filtered: _filtered,
                  loading:  _loading,
                  query:    _query,
                  onFilter: _filter,
                  onOpen:   _openMushaf,
                ),
                _JuzTab(
                  surahs: _surahs,
                  onOpen: _openMushaf,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// SURAHS TAB
// ═══════════════════════════════════════════════════════════════════
class _SurahsTab extends StatelessWidget {
  final List<SurahInfo> surahs;
  final List<SurahInfo> filtered;
  final bool loading;
  final String query;
  final void Function(String) onFilter;
  final void Function(int surah, int page) onOpen;

  const _SurahsTab({
    required this.surahs,
    required this.filtered,
    required this.loading,
    required this.query,
    required this.onFilter,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ── Search bar ──────────────────────────────────────────────
        Container(
          color: MushafColors.headerGreenDark,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: TextField(
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'Cairo', fontSize: 14, color: Colors.white,
            ),
            cursorColor: MushafColors.ornamentGold,
            decoration: InputDecoration(
              hintText: 'ابحث عن سورة بالاسم أو الرقم...',
              hintTextDirection: TextDirection.rtl,
              hintStyle: const TextStyle(
                fontFamily: 'Cairo', fontSize: 13, color: Colors.white38,
              ),
              filled: true,
              fillColor: Colors.white10,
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
            onChanged: onFilter,
          ),
        ),

        if (loading)
          const Expanded(
            child: Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
                strokeWidth: 2,
              ),
            ),
          )
        else if (filtered.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_off_rounded,
                      color: MushafColors.borderGold.withOpacity(0.4), size: 48),
                  const SizedBox(height: 12),
                  const Text('لم يُعثر على سورة',
                      style: TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 20,
                        color: MushafColors.textLight,
                      )),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: filtered.length,
              itemBuilder: (_, i) => _SurahTile(
                surah: filtered[i],
                onOpen: onOpen,
              ),
            ),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// SURAH TILE
// ═══════════════════════════════════════════════════════════════════
class _SurahTile extends StatelessWidget {
  final SurahInfo surah;
  final void Function(int surah, int page) onOpen;

  const _SurahTile({required this.surah, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final isMeccan = surah.revelationType.toLowerCase() == 'meccan' ||
                     surah.revelationType == 'مكية';

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onOpen(surah.number, surah.page),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: MushafColors.borderGold.withOpacity(0.2),
                width: 0.8,
              ),
            ),
            child: Row(
              children: [
                // Diamond number badge
                SizedBox(
                  width: 42, height: 42,
                  child: CustomPaint(
                    painter: _DiamondPainter(number: surah.number),
                  ),
                ),
                const SizedBox(width: 14),

                // Surah name info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        surah.name,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'Scheherazade',
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: MushafColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            surah.nameEn,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: MushafColors.textLight,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 1, height: 10,
                            color: MushafColors.borderGold.withOpacity(0.4),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${surah.ayahCount} آية',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: MushafColors.textLight,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _typeBadge(isMeccan),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Right: page + actions
                Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Page number
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: MushafColors.headerGreen.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: MushafColors.headerGreen.withOpacity(0.3),
                          width: 0.8,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text('صفحة',
                              style: TextStyle(
                                fontFamily: 'Cairo', fontSize: 8,
                                color: MushafColors.textLight,
                              )),
                          Text(
                            '${surah.page}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: MushafColors.headerGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Recite button
                    GestureDetector(
                      onTap: () => Navigator.push(context, MaterialPageRoute(
                        builder: (_) => RecitationScreen(
                          surahNumber: surah.number,
                          ayahNumber:  1,
                        ),
                      )),
                      child: Container(
                        width: 32, height: 28,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1565C0).withOpacity(0.08),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF1565C0).withOpacity(0.3),
                          ),
                        ),
                        child: const Icon(Icons.mic_rounded,
                            size: 14, color: Color(0xFF1565C0)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _typeBadge(bool isMeccan) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: isMeccan
            ? MushafColors.accentGoldBg
            : MushafColors.headerGreen.withOpacity(0.07),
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
          color: isMeccan ? MushafColors.borderGold : MushafColors.headerGreen,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// JUZ TAB
// ═══════════════════════════════════════════════════════════════════
class _JuzTab extends StatefulWidget {
  final List<SurahInfo> surahs;
  final void Function(int surah, int page) onOpen;

  const _JuzTab({required this.surahs, required this.onOpen});

  @override
  State<_JuzTab> createState() => _JuzTabState();
}

class _JuzTabState extends State<_JuzTab> {
  final Set<int> _expanded = {};

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      itemCount: 30,
      itemBuilder: (_, i) => _buildJuzCard(i),
    );
  }

  Widget _buildJuzCard(int i) {
    final juzNum    = i + 1;
    final startPage = kJuzStartPages[i];
    final endPage   = i < 29 ? kJuzStartPages[i + 1] - 1 : 604;
    final isExpanded = _expanded.contains(juzNum);

    // Surahs starting in this juz
    final juzSurahs = widget.surahs.where((s) =>
        s.page >= startPage && s.page <= endPage).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: MushafColors.borderGold.withOpacity(0.25),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // ── Juz header ──────────────────────────────────────────
          InkWell(
            borderRadius: isExpanded
                ? const BorderRadius.vertical(top: Radius.circular(12))
                : BorderRadius.circular(12),
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expanded.remove(juzNum);
                } else {
                  _expanded.add(juzNum);
                }
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isExpanded
                      ? [
                          MushafColors.headerGreenDark.withOpacity(0.05),
                          MushafColors.headerGreen.withOpacity(0.03),
                        ]
                      : [Colors.white, Colors.white],
                ),
                borderRadius: isExpanded
                    ? const BorderRadius.vertical(top: Radius.circular(12))
                    : BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  // Juz circle
                  _JuzCircle(number: juzNum, isExpanded: isExpanded),
                  const SizedBox(width: 14),

                  // Info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          kJuzNames[i],
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: 'Scheherazade',
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                            color: isExpanded
                                ? MushafColors.headerGreen
                                : MushafColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              kJuzStartSurahNames[i],
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: MushafColors.textLight,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 1, height: 10,
                              color: MushafColors.borderGold.withOpacity(0.4),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'ص $startPage – $endPage',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: MushafColors.textLight,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 8),

                  // Open juz + expand arrow
                  Column(
                    children: [
                      GestureDetector(
                        onTap: () => widget.onOpen(
                          juzSurahs.isNotEmpty ? juzSurahs.first.number : 1,
                          startPage,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: MushafColors.headerGreen.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: MushafColors.headerGreen.withOpacity(0.3),
                            ),
                          ),
                          child: Text(
                            'افتح',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: MushafColors.headerGreen,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: MushafColors.textLight.withOpacity(0.6),
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // ── Expanded: Surah list ───────────────────────────────
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: _buildJuzSurahList(juzSurahs, startPage),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 280),
            sizeCurve: Curves.easeInOut,
          ),
        ],
      ),
    );
  }

  Widget _buildJuzSurahList(List<SurahInfo> surahs, int juzStartPage) {
    if (surahs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'جارٍ التحميل...',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Cairo', fontSize: 12,
            color: MushafColors.textLight,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: MushafColors.borderGold.withOpacity(0.2),
          ),
        ),
      ),
      child: Column(
        children: [
          // Surah rows
          ...surahs.map((s) {
            final isMeccan = s.revelationType.toLowerCase() == 'meccan' ||
                             s.revelationType == 'مكية';
            return InkWell(
              onTap: () => widget.onOpen(s.number, s.page),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: MushafColors.borderGold.withOpacity(0.1),
                      width: 0.5,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    // Mini diamond
                    SizedBox(
                      width: 34, height: 34,
                      child: CustomPaint(
                        painter: _DiamondPainter(number: s.number),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Name
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            s.name,
                            textDirection: TextDirection.rtl,
                            style: const TextStyle(
                              fontFamily: 'Scheherazade',
                              fontSize: 19,
                              color: MushafColors.textPrimary,
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '${s.ayahCount} آية',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 9,
                                  color: MushafColors.textLight,
                                ),
                              ),
                              const SizedBox(width: 6),
                              _miniTypeBadge(isMeccan),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 10),

                    // Page
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text('ص',
                            style: const TextStyle(
                              fontFamily: 'Cairo', fontSize: 8,
                              color: MushafColors.textLight,
                            )),
                        Text(
                          '${s.page}',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: MushafColors.headerGreen,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 12,
                      color: MushafColors.textLight.withOpacity(0.4),
                    ),
                  ],
                ),
              ),
            );
          }),

          // Bottom: juz open button
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: MushafColors.headerGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  elevation: 0,
                ),
                onPressed: () => widget.onOpen(
                  surahs.isNotEmpty ? surahs.first.number : 1,
                  juzStartPage,
                ),
                icon: const Icon(Icons.menu_book_rounded, size: 16),
                label: Text(
                  'اقرأ هذا الجزء من صفحة $juzStartPage',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniTypeBadge(bool isMeccan) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: isMeccan
            ? MushafColors.accentGoldBg
            : MushafColors.headerGreen.withOpacity(0.07),
        borderRadius: BorderRadius.circular(3),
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
          fontSize: 8,
          color: isMeccan ? MushafColors.borderGold : MushafColors.headerGreen,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// JUZ CIRCLE — Circular badge for juz number
// ═══════════════════════════════════════════════════════════════════
class _JuzCircle extends StatelessWidget {
  final int  number;
  final bool isExpanded;

  const _JuzCircle({required this.number, required this.isExpanded});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48, height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end:   Alignment.bottomRight,
          colors: isExpanded
              ? [MushafColors.headerGreen, MushafColors.headerGreenDark]
              : [
                  MushafColors.borderGold.withOpacity(0.25),
                  MushafColors.borderGold.withOpacity(0.1),
                ],
        ),
        border: Border.all(
          color: isExpanded
              ? MushafColors.headerGreen
              : MushafColors.borderGold.withOpacity(0.6),
          width: 1.5,
        ),
        boxShadow: isExpanded
            ? [
                BoxShadow(
                  color: MushafColors.headerGreen.withOpacity(0.25),
                  blurRadius: 8,
                )
              ]
            : null,
      ),
      child: Center(
        child: Text(
          _toAr(number),
          style: TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: isExpanded ? Colors.white : MushafColors.borderGold,
          ),
        ),
      ),
    );
  }

  String _toAr(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }
}

// ═══════════════════════════════════════════════════════════════════
// DIAMOND PAINTER — Surah number badge
// ═══════════════════════════════════════════════════════════════════
class _DiamondPainter extends CustomPainter {
  final int number;
  _DiamondPainter({required this.number});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;
    final r  = math.min(size.width, size.height) / 2 - 1.5;

    final path = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.72, cy)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.72, cy)
      ..close();

    canvas.drawPath(path,
        Paint()
          ..color = MushafColors.accentGoldBg
          ..style = PaintingStyle.fill);
    canvas.drawPath(path,
        Paint()
          ..color = MushafColors.borderGold.withOpacity(0.65)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke);

    final tp = TextPainter(
      text: TextSpan(
        text: '$number',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: number > 99 ? 9 : number > 9 ? 11 : 13,
          fontWeight: FontWeight.bold,
          color: MushafColors.borderGold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_DiamondPainter old) => old.number != number;
}

// ═══════════════════════════════════════════════════════════════════
// ISLAMIC PATTERN PAINTER — Background decoration
// ═══════════════════════════════════════════════════════════════════
class _IslamicPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.04)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    // Simple geometric star pattern
    const step = 40.0;
    for (double x = 0; x < size.width + step; x += step) {
      for (double y = 0; y < size.height + step; y += step) {
        final cx = x;
        final cy = y;
        const r  = 14.0;
        // Draw 8-pointed star outline
        final path = Path();
        for (int k = 0; k < 8; k++) {
          final outerA = k * math.pi / 4;
          final innerA = outerA + math.pi / 8;
          final ox = cx + r * math.cos(outerA);
          final oy = cy + r * math.sin(outerA);
          final ix = cx + r * 0.42 * math.cos(innerA);
          final iy = cy + r * 0.42 * math.sin(innerA);
          if (k == 0) {
            path.moveTo(ox, oy);
          } else {
            path.lineTo(ox, oy);
          }
          path.lineTo(ix, iy);
        }
        path.close();
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_IslamicPatternPainter old) => false;
}
