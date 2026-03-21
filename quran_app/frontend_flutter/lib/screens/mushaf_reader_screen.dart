// ═══════════════════════════════════════════════════════════════════
// MUSHAF READER SCREEN v2 — مصحف المدينة الرقمي الحقيقي
// ═══════════════════════════════════════════════════════════════════
// Authentic Mushaf Al-Madinah digital replica:
//  • Real parchment cream background with warm paper texture
//  • Authentic double gold border frame with ornamental corners
//  • Surah header with ornate gold decorations
//  • Bismillah centered in dedicated box
//  • Ayah number markers (traditional flower/rosette style)
//  • Juz/Hizb/Rub markers displayed in top header
//  • Tajweed color coding (togglable)
//  • PageView with RTL book-like swipe animation
//  • Page curl shadow effect
//  • Bottom toolbar: jump, index, bookmark, audio, recite, settings
//  • Night mode (dark parchment)
//  • Font size adjustment
//  • Bookmarks saved locally
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import '../widgets/mushaf_page_widget.dart';
import 'recitation_screen.dart';

// ─────────────────────────────────────────────────────────────────────
// DATA MODELS
// ─────────────────────────────────────────────────────────────────────
class QuranPageData {
  final int    pageNumber;
  final int    juzNumber;
  final int    hizbNumber;
  final String surahName;
  final String surahNameEn;
  final int    surahNumber;
  final bool   showBismillah;
  final List<QuranLineData> lines;

  const QuranPageData({
    required this.pageNumber,
    required this.juzNumber,
    required this.hizbNumber,
    required this.surahName,
    required this.surahNameEn,
    required this.surahNumber,
    required this.showBismillah,
    required this.lines,
  });
}

class QuranLineData {
  final List<MushafWord> words;
  final bool isSurahHeader;
  final bool isBismillah;
  final String? surahName;
  final int? surahNumber;

  const QuranLineData({
    required this.words,
    this.isSurahHeader = false,
    this.isBismillah   = false,
    this.surahName,
    this.surahNumber,
  });
}

// ─────────────────────────────────────────────────────────────────────
// MUSHAF READER SCREEN
// ─────────────────────────────────────────────────────────────────────
class MushafReaderScreen extends StatefulWidget {
  final int initialSurah;
  final int initialAyah;
  final int initialPage;

  const MushafReaderScreen({
    super.key,
    this.initialSurah = 1,
    this.initialAyah  = 1,
    this.initialPage  = 1,
  });

  @override
  State<MushafReaderScreen> createState() => _MushafReaderScreenState();
}

class _MushafReaderScreenState extends State<MushafReaderScreen>
    with TickerProviderStateMixin {

  // ── State ──────────────────────────────────────────────────────────
  late PageController _pageCtrl;
  int    _currentPage    = 1;
  int    _currentSurah   = 1;
  int    _currentAyah    = 1;
  bool   _nightMode      = false;
  bool   _tajweedMode    = false;
  bool   _showToolbar    = true;
  double _fontSize       = 26.0;
  bool   _loading        = true;
  Set<int> _bookmarks    = {};
  String _currentSurahName = 'القرآن الكريم';
  int    _currentJuz     = 1;

  final Map<int, QuranPageData> _pageCache = {};
  static const int kTotalPages = 604;

  late AnimationController _toolbarAnim;
  Timer? _toolbarTimer;

  // ── Init ───────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _currentPage  = widget.initialPage.clamp(1, kTotalPages);
    _currentSurah = widget.initialSurah;
    _currentAyah  = widget.initialAyah;

    _pageCtrl = PageController(initialPage: _currentPage - 1);

    _toolbarAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );

    _loadPrefs();
    _loadPage(_currentPage);
    _autoHideToolbar();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _toolbarAnim.dispose();
    _toolbarTimer?.cancel();
    super.dispose();
  }

  // ── Prefs ──────────────────────────────────────────────────────────
  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _nightMode   = p.getBool('night_mode')   ?? false;
      _tajweedMode = p.getBool('tajweed_mode') ?? false;
      _fontSize    = p.getDouble('font_size')  ?? 26.0;
      final bkList = p.getStringList('bookmarks') ?? [];
      _bookmarks   = bkList.map(int.parse).toSet();
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('night_mode',  _nightMode);
    await p.setBool('tajweed_mode', _tajweedMode);
    await p.setDouble('font_size',  _fontSize);
    await p.setStringList('bookmarks', _bookmarks.map((b) => b.toString()).toList());
  }

  // ── Page loading ───────────────────────────────────────────────────
  Future<void> _loadPage(int pageNum) async {
    if (_pageCache.containsKey(pageNum)) {
      if (mounted) {
        final d = _pageCache[pageNum]!;
        setState(() {
          _loading = false;
          _currentSurahName = d.surahName;
          _currentJuz = d.juzNumber;
        });
      }
      return;
    }
    if (mounted) setState(() => _loading = true);

    try {
      final pageData = await apiV2.getPage(pageNum);
      if (!mounted) return;

      final lines = <QuranLineData>[];
      bool addedSurahHeader = false;
      bool addedBismillah   = false;
      int  currentSurah     = 0;
      String surahName      = '';
      String surahNameEn    = '';
      int  juzNum           = 1;
      int  hizbNum          = 1;
      bool showBism         = true;

      for (final ayah in pageData.ayahs) {
        if (ayah.surahNumber != currentSurah) {
          currentSurah     = ayah.surahNumber;
          surahName        = ayah.surahName;
          surahNameEn      = ayah.surahNameEn;
          showBism         = ayah.surahNumber != 9;
          addedSurahHeader = false;
          addedBismillah   = false;
        }

        juzNum  = ayah.juz;
        hizbNum = (ayah.hizb ?? 1);

        if (!addedSurahHeader) {
          lines.add(QuranLineData(
            words: [], isSurahHeader: true,
            surahName: ayah.surahName, surahNumber: currentSurah,
          ));
          addedSurahHeader = true;
        }

        if (!addedBismillah && showBism && ayah.surahNumber != 1) {
          lines.add(const QuranLineData(words: [], isBismillah: true));
          addedBismillah = true;
        }

        final mushafWords = ayah.words.asMap().entries.map((e) => MushafWord(
          text:       e.value,
          ayahNumber: ayah.ayahNumber,
          wordIndex:  e.key,
          isAyahEnd:  e.key == ayah.words.length - 1,
          status:     WordStatus.pending,
        )).toList();

        lines.add(QuranLineData(words: mushafWords));
      }

      final page = QuranPageData(
        pageNumber:    pageNum,
        juzNumber:     juzNum,
        hizbNumber:    hizbNum,
        surahName:     surahName,
        surahNameEn:   surahNameEn,
        surahNumber:   currentSurah,
        showBismillah: showBism,
        lines:         lines,
      );

      if (mounted) {
        setState(() {
          _pageCache[pageNum] = page;
          _loading = false;
          if (pageNum == _currentPage) {
            _currentSurahName = surahName;
            _currentJuz = juzNum;
          }
        });
      }
    } catch (e) {
      debugPrint('Load page error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Toolbar ────────────────────────────────────────────────────────
  void _toggleToolbar() {
    HapticFeedback.selectionClick();
    _toolbarTimer?.cancel();
    if (_showToolbar) {
      _toolbarAnim.reverse().then((_) {
        if (mounted) setState(() => _showToolbar = false);
      });
    } else {
      setState(() => _showToolbar = true);
      _toolbarAnim.forward();
      _autoHideToolbar();
    }
  }

  void _autoHideToolbar() {
    _toolbarTimer?.cancel();
    _toolbarTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _showToolbar) {
        _toolbarAnim.reverse().then((_) {
          if (mounted) setState(() => _showToolbar = false);
        });
      }
    });
  }

  // ── Page navigation ────────────────────────────────────────────────
  void _goToPage(int page) {
    page = page.clamp(1, kTotalPages);
    _pageCtrl.animateToPage(
      page - 1,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
    );
  }

  void _onPageChanged(int idx) {
    final page = idx + 1;
    setState(() => _currentPage = page);
    _loadPage(page);
    if (page > 1) _loadPage(page - 1);
    if (page < kTotalPages) _loadPage(page + 1);
  }

  // ── Bookmarks ──────────────────────────────────────────────────────
  void _toggleBookmark() {
    HapticFeedback.mediumImpact();
    setState(() {
      if (_bookmarks.contains(_currentPage)) {
        _bookmarks.remove(_currentPage);
        _showSnack('تم حذف الإشارة — صفحة $_currentPage');
      } else {
        _bookmarks.add(_currentPage);
        _showSnack('✦ تم حفظ الصفحة $_currentPage');
      }
    });
    _savePrefs();
  }

  // ── BUILD ──────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final bg = _nightMode
        ? const Color(0xFF1A1209)
        : const Color(0xFFF5EDDA);

    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor:          Colors.transparent,
      statusBarIconBrightness: _nightMode ? Brightness.light : Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleToolbar,
        child: Stack(
          children: [
            // ── Page viewer with book-like flip ────────────────────
            PageView.builder(
              controller:    _pageCtrl,
              reverse:       true, // Arabic RTL: swipe left = next page
              itemCount:     kTotalPages,
              onPageChanged: _onPageChanged,
              itemBuilder:   (ctx, idx) {
                final page = idx + 1;
                _loadPage(page);
                return _buildPageContainer(page, bg);
              },
            ),

            // ── Top overlay bar ────────────────────────────────────
            AnimatedBuilder(
              animation: _toolbarAnim,
              builder: (_, __) => Positioned(
                top: 0, left: 0, right: 0,
                child: FadeTransition(
                  opacity: _toolbarAnim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, -1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(parent: _toolbarAnim, curve: Curves.easeOut)),
                    child: _buildTopBar(),
                  ),
                ),
              ),
            ),

            // ── Bottom overlay bar ─────────────────────────────────
            AnimatedBuilder(
              animation: _toolbarAnim,
              builder: (_, __) => Positioned(
                bottom: 0, left: 0, right: 0,
                child: FadeTransition(
                  opacity: _toolbarAnim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(parent: _toolbarAnim, curve: Curves.easeOut)),
                    child: _buildBottomBar(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Top bar ──────────────────────────────────────────────────────
  Widget _buildTopBar() {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 2,
        bottom: 10,
        left: 4,
        right: 4,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end:   Alignment.bottomCenter,
          colors: _nightMode
              ? [const Color(0xFF1A1209).withOpacity(0.97), const Color(0xFF1A1209).withOpacity(0)]
              : [MushafColors.headerGreenDark.withOpacity(0.96), MushafColors.headerGreenDark.withOpacity(0)],
        ),
      ),
      child: Row(
        children: [
          // Back button
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
            onPressed: () => Navigator.pop(context),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),

          // Left info (Juz)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              border: Border.all(color: MushafColors.ornamentGold.withOpacity(0.7), width: 1),
              borderRadius: BorderRadius.circular(4),
              color: Colors.white.withOpacity(0.1),
            ),
            child: Text(
              'الجزء $_currentJuz',
              style: const TextStyle(
                fontFamily: 'Amiri',
                fontSize: 11,
                color: Colors.white,
              ),
            ),
          ),

          // Center: surah name + page
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _currentSurahName.isNotEmpty ? _currentSurahName : 'القرآن الكريم',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    height: 1.3,
                  ),
                ),
                Text(
                  'صفحة ${_toAr(_currentPage)} من ${_toAr(kTotalPages)}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 9,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),

          // Right: settings
          IconButton(
            icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
            onPressed: _showSettingsSheet,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
        ],
      ),
    );
  }

  // ── Bottom bar ─────────────────────────────────────────────────
  Widget _buildBottomBar() {
    final isBookmarked = _bookmarks.contains(_currentPage);
    final bg = _nightMode
        ? const Color(0xFF1A1209)
        : MushafColors.pageBackground;
    final borderC = _nightMode ? MushafColors.darkBorder : MushafColors.borderGold;

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 4,
        top: 4,
        left: 8,
        right: 8,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end:   Alignment.topCenter,
          colors: _nightMode
              ? [const Color(0xFF1A1209).withOpacity(0.98), const Color(0xFF1A1209).withOpacity(0)]
              : [MushafColors.pageBackground.withOpacity(0.98), MushafColors.pageBackground.withOpacity(0)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Page progress slider ──────────────────────────────────
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor:   MushafColors.headerGreen,
              inactiveTrackColor: MushafColors.borderGold.withOpacity(0.25),
              thumbColor:         MushafColors.headerGreen,
              overlayColor:       MushafColors.headerGreen.withOpacity(0.12),
              trackHeight:        2.5,
              thumbShape:  const RoundSliderThumbShape(enabledThumbRadius: 7),
              valueIndicatorColor: MushafColors.headerGreen,
              valueIndicatorShape: const PaddleSliderValueIndicatorShape(),
              valueIndicatorTextStyle: const TextStyle(
                fontFamily: 'Cairo', fontSize: 11, color: Colors.white,
              ),
            ),
            child: Slider(
              value:     _currentPage.toDouble(),
              min:       1,
              max:       kTotalPages.toDouble(),
              divisions: kTotalPages - 1,
              label:     'صفحة $_currentPage',
              onChanged: (v) => setState(() => _currentPage = v.round()),
              onChangeEnd: (v) => _goToPage(v.round()),
            ),
          ),

          // ── Action buttons ────────────────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(
              color: _nightMode
                  ? const Color(0xFF2A1F10).withOpacity(0.9)
                  : const Color(0xFFFDF8EF).withOpacity(0.95),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: borderC.withOpacity(0.4),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // Previous (right in RTL = next page number)
                _navBtn(
                  icon: Icons.navigate_next_rounded,
                  label: 'السابقة',
                  onTap: () => _goToPage(_currentPage + 1),
                ),

                _divider(),

                // Index
                _navBtn(
                  icon: Icons.format_list_bulleted_rounded,
                  label: 'الفهرس',
                  onTap: _showIndexSheet,
                ),

                _divider(),

                // Recite
                _navBtn(
                  icon: Icons.mic_rounded,
                  label: 'تلاوة',
                  color: MushafColors.headerGreen,
                  onTap: _startRecitation,
                ),

                _divider(),

                // Bookmark
                _navBtn(
                  icon: isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  label: 'علامة',
                  color: isBookmarked ? MushafColors.ornamentGold : null,
                  onTap: _toggleBookmark,
                ),

                _divider(),

                // Jump to page
                _navBtn(
                  icon: Icons.find_in_page_outlined,
                  label: 'انتقال',
                  onTap: _showPageJumpDialog,
                ),

                _divider(),

                // Next (left in RTL)
                _navBtn(
                  icon: Icons.navigate_before_rounded,
                  label: 'التالية',
                  onTap: () => _goToPage(_currentPage - 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(
      width: 0.5,
      height: 28,
      color: (_nightMode ? MushafColors.darkBorder : MushafColors.borderGold).withOpacity(0.3),
    );
  }

  Widget _navBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    final c = color ?? (_nightMode ? MushafColors.darkText : MushafColors.textSecondary);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c, size: 22),
            const SizedBox(height: 3),
            Text(label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 9,
                  color: c,
                  fontWeight: FontWeight.w500,
                )),
          ],
        ),
      ),
    );
  }

  // ── Page container with shadow ─────────────────────────────────
  Widget _buildPageContainer(int pageNum, Color bg) {
    final pageData = _pageCache[pageNum];

    return Container(
      color: bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 52, 8, 80),
          child: pageData == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation(
                          _nightMode ? MushafColors.ornamentGold : MushafColors.headerGreen,
                        ),
                        strokeWidth: 2,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'جارٍ تحميل الصفحة...',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: _nightMode ? MushafColors.darkText : MushafColors.textLight,
                        ),
                      ),
                    ],
                  ),
                )
              : _MushafFullPageV2(
                  data:        pageData,
                  nightMode:   _nightMode,
                  tajweedMode: _tajweedMode,
                  fontSize:    _fontSize,
                  onWordTap:   (surah, ayah) => _showTafsirPanel(surah, ayah),
                ),
        ),
      ),
    );
  }

  // ── Settings sheet ─────────────────────────────────────────────
  void _showSettingsSheet() {
    HapticFeedback.lightImpact();
    final bg = _nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground;
    final tc = _nightMode ? MushafColors.darkText : MushafColors.textPrimary;

    showModalBottomSheet(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44, height: 4,
                decoration: BoxDecoration(
                  color: MushafColors.borderGold.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text('الإعدادات', style: TextStyle(
                fontFamily: 'Scheherazade', fontSize: 22,
                fontWeight: FontWeight.bold,
                color: MushafColors.headerGreen,
              )),
              const SizedBox(height: 16),

              // Night mode
              _settingTile(
                icon: Icons.bedtime_rounded,
                label: 'الوضع الليلي',
                bg: bg, tc: tc,
                child: Switch(
                  value: _nightMode,
                  activeColor: MushafColors.headerGreen,
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _nightMode = v);
                    _savePrefs();
                  },
                ),
              ),

              // Tajweed
              _settingTile(
                icon: Icons.palette_rounded,
                label: 'ألوان التجويد',
                bg: bg, tc: tc,
                child: Switch(
                  value: _tajweedMode,
                  activeColor: MushafColors.headerGreen,
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _tajweedMode = v);
                    _savePrefs();
                  },
                ),
              ),

              // Font size
              _settingTile(
                icon: Icons.text_fields_rounded,
                label: 'حجم الخط  ${_fontSize.toInt()}',
                bg: bg, tc: tc,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      color: MushafColors.headerGreen,
                      onPressed: () {
                        setS(() => _fontSize = (_fontSize - 2).clamp(18.0, 38.0));
                        setState(() => _fontSize = _fontSize);
                        _savePrefs();
                      },
                    ),
                    Text('${_fontSize.toInt()}',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 16, color: tc)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      color: MushafColors.headerGreen,
                      onPressed: () {
                        setS(() => _fontSize = (_fontSize + 2).clamp(18.0, 38.0));
                        setState(() => _fontSize = _fontSize);
                        _savePrefs();
                      },
                    ),
                  ],
                ),
              ),

              // Bookmarks list
              if (_bookmarks.isNotEmpty) ...[
                const SizedBox(height: 8),
                Divider(color: MushafColors.borderGold.withOpacity(0.3)),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('إشاراتي المرجعية',
                      style: TextStyle(
                        fontFamily: 'Scheherazade', fontSize: 18,
                        color: MushafColors.headerGreen,
                      )),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _bookmarks.map((p) => ActionChip(
                    label: Text('صفحة $p',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
                    backgroundColor: MushafColors.accentGoldBg,
                    side: const BorderSide(color: MushafColors.borderGold, width: 0.8),
                    onPressed: () {
                      Navigator.pop(context);
                      _goToPage(p);
                    },
                  )).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingTile({
    required IconData icon,
    required String label,
    required Widget child,
    required Color bg,
    required Color tc,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, color: MushafColors.headerGreen, size: 20),
          const SizedBox(width: 14),
          Expanded(child: Text(label,
              style: TextStyle(fontFamily: 'Cairo', fontSize: 14, color: tc))),
          child,
        ],
      ),
    );
  }

  // ── Index sheet ────────────────────────────────────────────────
  void _showIndexSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _IndexBottomSheet(
        nightMode: _nightMode,
        currentPage: _currentPage,
        onPageSelected: (page) {
          Navigator.pop(context);
          _goToPage(page);
        },
      ),
    );
  }

  // ── Page jump dialog ───────────────────────────────────────────
  void _showPageJumpDialog() {
    final ctrl = TextEditingController(text: '$_currentPage');
    final bg = _nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground;

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: MushafColors.borderGold, width: 1),
        ),
        title: const Text('انتقال إلى صفحة',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Scheherazade', fontSize: 20)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            hintText: '١ — ٦٠٤',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: MushafColors.headerGreen, width: 2),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: MushafColors.headerGreen),
            onPressed: () {
              final p = int.tryParse(ctrl.text);
              Navigator.pop(context);
              if (p != null) _goToPage(p);
            },
            child: const Text('انتقال',
                style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ── Recitation ──────────────────────────────────────────────────
  void _startRecitation() {
    final pageData = _pageCache[_currentPage];
    if (pageData == null) return;
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => RecitationScreen(
        surahNumber: pageData.surahNumber,
        ayahNumber:  1,
      ),
    ));
  }

  // ── Tafsir panel ───────────────────────────────────────────────
  void _showTafsirPanel(int surahNumber, int ayahNumber) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TafsirPanel(
        surahNumber: surahNumber,
        ayahNumber:  ayahNumber,
        nightMode:   _nightMode,
      ),
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontFamily: 'Cairo')),
      backgroundColor: MushafColors.headerGreenDark,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
  }

  String _toAr(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }
}

// ═══════════════════════════════════════════════════════════════════
// FULL PAGE RENDERER v2 — Authentic Mushaf Al-Madinah Layout
// ═══════════════════════════════════════════════════════════════════
class _MushafFullPageV2 extends StatelessWidget {
  final QuranPageData data;
  final bool nightMode;
  final bool tajweedMode;
  final double fontSize;
  final void Function(int surah, int ayah)? onWordTap;

  const _MushafFullPageV2({
    required this.data,
    required this.nightMode,
    required this.tajweedMode,
    required this.fontSize,
    this.onWordTap,
  });

  Color get _bg      => nightMode ? const Color(0xFF1A1209)  : const Color(0xFFFDF8EF);
  Color get _border  => nightMode ? const Color(0xFF8B6914)  : const Color(0xFFB8860B);
  Color get _textC   => nightMode ? const Color(0xFFF5E6CC)  : const Color(0xFF1A0A00);
  Color get _goldC   => nightMode ? const Color(0xFFC8A84B)  : const Color(0xFFB8860B);
  Color get _greenC  => nightMode ? const Color(0xFF4CAF82)  : const Color(0xFF1A5C3A);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(nightMode ? 0.6 : 0.2),
            blurRadius: 16,
            offset: const Offset(0, 4),
            spreadRadius: 1,
          ),
          if (!nightMode)
            BoxShadow(
              color: const Color(0xFFB8860B).withOpacity(0.15),
              blurRadius: 8,
              offset: const Offset(3, 0),
            ),
        ],
      ),
      child: CustomPaint(
        painter: _MushafBorderPainter(borderColor: _border, bgColor: _bg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            children: [
              // ── Top: Juz + Page + Hizb ─────────────────────────
              _buildPageHeader(),
              const SizedBox(height: 8),

              // ── Lines ──────────────────────────────────────────
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: data.lines.map(_buildLine).toList(),
                ),
              ),

              const SizedBox(height: 6),
              // ── Footer ────────────────────────────────────────
              _buildPageFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _headerChip('الجزء ${data.juzNumber}'),
        Text(
          _toAr(data.pageNumber),
          style: TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 13,
            color: _textC.withOpacity(0.6),
          ),
        ),
        _headerChip(
          data.surahName.length > 12
              ? data.surahName.substring(0, 12)
              : data.surahName,
        ),
      ],
    );
  }

  Widget _headerChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: _goldC.withOpacity(0.5), width: 0.8),
        borderRadius: BorderRadius.circular(3),
        color: _goldC.withOpacity(0.06),
      ),
      child: Text(text,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 10,
            color: _textC.withOpacity(0.75),
          )),
    );
  }

  Widget _buildLine(QuranLineData line) {
    if (line.isSurahHeader) return _buildSurahHeader(line.surahName ?? '');
    if (line.isBismillah)   return _buildBismillahLine();
    if (line.words.isEmpty) return const SizedBox(height: 2);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Wrap(
              textDirection: TextDirection.rtl,
              alignment: WrapAlignment.center,
              spacing: 3,
              runSpacing: 1,
              children: line.words.map(_buildWord).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSurahHeader(String name) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: nightMode
              ? [const Color(0xFF2A1F10), const Color(0xFF1F1608)]
              : [const Color(0xFFFFF9F0), const Color(0xFFFFF3E0)],
        ),
        border: Border.all(color: _goldC, width: 1.5),
        borderRadius: BorderRadius.circular(3),
        boxShadow: [
          BoxShadow(
            color: _goldC.withOpacity(0.2),
            blurRadius: 4,
          ),
        ],
      ),
      child: Column(
        children: [
          // Top rosette ornament
          _buildSurahOrnament(),
          const SizedBox(height: 3),
          Text(
            name,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _greenC,
              height: 1.4,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 3),
          _buildSurahOrnament(),
        ],
      ),
    );
  }

  Widget _buildSurahOrnament() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('❁', style: TextStyle(fontSize: 9, color: _goldC)),
        const SizedBox(width: 4),
        Text('﴿', style: TextStyle(
          fontFamily: 'Scheherazade', fontSize: 13,
          color: _goldC, fontWeight: FontWeight.bold,
        )),
        const SizedBox(width: 4),
        Container(width: 18, height: 1, color: _goldC.withOpacity(0.5)),
        const SizedBox(width: 4),
        Text('✦', style: TextStyle(fontSize: 8, color: _goldC)),
        const SizedBox(width: 4),
        Container(width: 18, height: 1, color: _goldC.withOpacity(0.5)),
        const SizedBox(width: 4),
        Text('﴾', style: TextStyle(
          fontFamily: 'Scheherazade', fontSize: 13,
          color: _goldC, fontWeight: FontWeight.bold,
        )),
        const SizedBox(width: 4),
        Text('❁', style: TextStyle(fontSize: 9, color: _goldC)),
      ],
    );
  }

  Widget _buildBismillahLine() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: fontSize * 0.88,
          height: 1.8,
          color: _textC,
        ),
      ),
    );
  }

  Widget _buildWord(MushafWord word) {
    Color wColor = _textC;

    if (tajweedMode) {
      final rule = TajweedEngine.classify(word.text);
      if (rule != null) wColor = TajweedColors.forRule(rule);
    }

    switch (word.status) {
      case WordStatus.correct:     wColor = MushafColors.wordCorrect;   break;
      case WordStatus.almostCorrect: wColor = MushafColors.wordAlmost;  break;
      case WordStatus.wrong:       wColor = MushafColors.wordWrong;     break;
      case WordStatus.missing:     wColor = MushafColors.wordMissing;   break;
      default: break;
    }

    final wordWidget = GestureDetector(
      onLongPress: onWordTap != null
          ? () => onWordTap!(word.ayahNumber, word.wordIndex)
          : null,
      child: Text(
        word.text,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: fontSize,
          height: 2.1,
          color: wColor,
        ),
      ),
    );

    if (word.isAyahEnd) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          wordWidget,
          const SizedBox(width: 1),
          _AyahRosette(number: word.ayahNumber, color: _goldC),
          const SizedBox(width: 3),
        ],
      );
    }
    return wordWidget;
  }

  Widget _buildPageFooter() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          data.surahName,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 9,
            color: _textC.withOpacity(0.5),
          ),
        ),
        Text('✦',
            style: TextStyle(
              fontSize: 9,
              color: _goldC.withOpacity(0.55),
            )),
        Text(
          'ص ${_toAr(data.pageNumber)}',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 9,
            color: _textC.withOpacity(0.5),
          ),
        ),
      ],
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
// AYAH ROSETTE — Traditional ayah end marker
// ═══════════════════════════════════════════════════════════════════
class _AyahRosette extends StatelessWidget {
  final int   number;
  final Color color;
  const _AyahRosette({required this.number, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 26, height: 26,
      child: CustomPaint(painter: _AyahRosettePainter(number: number, color: color)),
    );
  }
}

class _AyahRosettePainter extends CustomPainter {
  final int   number;
  final Color color;
  _AyahRosettePainter({required this.number, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;
    final r  = math.min(size.width, size.height) / 2 - 1;

    // 8-petal rosette
    final petalPaint = Paint()
      ..color = color.withOpacity(0.15)
      ..style = PaintingStyle.fill;
    final outlinePaint = Paint()
      ..color = color
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final px = cx + r * 0.55 * math.cos(angle);
      final py = cy + r * 0.55 * math.sin(angle);
      canvas.drawCircle(Offset(px, py), r * 0.38, petalPaint);
    }

    // Outer ring
    canvas.drawCircle(Offset(cx, cy), r, outlinePaint);

    // Inner ring
    canvas.drawCircle(Offset(cx, cy), r * 0.55, outlinePaint);

    // Number
    final arabicNum = _toAr(number);
    final tp = TextPainter(
      text: TextSpan(
        text: arabicNum,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: size.width * (number > 9 ? 0.32 : 0.40),
          color: color,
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
  bool shouldRepaint(_AyahRosettePainter old) =>
      old.number != number || old.color != color;
}

// ═══════════════════════════════════════════════════════════════════
// MUSHAF BORDER PAINTER — Authentic double gold border
// ═══════════════════════════════════════════════════════════════════
class _MushafBorderPainter extends CustomPainter {
  final Color borderColor;
  final Color bgColor;

  _MushafBorderPainter({required this.borderColor, required this.bgColor});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = bgColor..style = PaintingStyle.fill,
    );

    // Outer border (thick)
    canvas.drawRect(
      Rect.fromLTRB(4, 4, size.width - 4, size.height - 4),
      Paint()
        ..color = borderColor
        ..strokeWidth = 3.0
        ..style = PaintingStyle.stroke,
    );

    // Ornamental corner squares
    final fillP = Paint()..color = borderColor..style = PaintingStyle.fill;
    const cs = 6.0;
    for (final o in [
      const Offset(1.5, 1.5),
      Offset(size.width - cs - 1.5, 1.5),
      Offset(1.5, size.height - cs - 1.5),
      Offset(size.width - cs - 1.5, size.height - cs - 1.5),
    ]) {
      canvas.drawRect(o & const Size(cs, cs), fillP);
    }

    // Mid-border ornaments (small dots on sides)
    final dotP = Paint()..color = borderColor..style = PaintingStyle.fill;
    final mid = [
      Offset(size.width / 2, 4),
      Offset(size.width / 2, size.height - 4),
      Offset(4, size.height / 2),
      Offset(size.width - 4, size.height / 2),
    ];
    for (final m in mid) {
      canvas.drawCircle(m, 2.5, dotP);
    }

    // Inner thin border
    canvas.drawRect(
      Rect.fromLTRB(10, 10, size.width - 10, size.height - 10),
      Paint()
        ..color = borderColor.withOpacity(0.35)
        ..strokeWidth = 0.8
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_MushafBorderPainter old) =>
      old.borderColor != borderColor || old.bgColor != bgColor;
}

// ═══════════════════════════════════════════════════════════════════
// INDEX BOTTOM SHEET — Juz + Surah tabbed index
// ═══════════════════════════════════════════════════════════════════
class _IndexBottomSheet extends StatefulWidget {
  final bool nightMode;
  final int  currentPage;
  final void Function(int page) onPageSelected;

  const _IndexBottomSheet({
    required this.nightMode,
    required this.currentPage,
    required this.onPageSelected,
  });

  @override
  State<_IndexBottomSheet> createState() => _IndexBottomSheetState();
}

class _IndexBottomSheetState extends State<_IndexBottomSheet>
    with SingleTickerProviderStateMixin {

  late TabController _tabCtrl;
  List<SurahInfo> _surahs   = [];
  List<SurahInfo> _filtered = [];
  bool _loading = true;
  String _query = '';

  // Juz starting pages (standard Hafs)
  static const List<int> kJuzPages = [
    1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
    201, 221, 242, 262, 282, 302, 322, 342, 362, 382,
    402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
  ];

  static const List<String> kJuzNames = [
    'الجزء الأول',    'الجزء الثاني',   'الجزء الثالث',  'الجزء الرابع',
    'الجزء الخامس',   'الجزء السادس',   'الجزء السابع',  'الجزء الثامن',
    'الجزء التاسع',   'الجزء العاشر',   'الجزء الحادي عشر', 'الجزء الثاني عشر',
    'الجزء الثالث عشر', 'الجزء الرابع عشر', 'الجزء الخامس عشر', 'الجزء السادس عشر',
    'الجزء السابع عشر', 'الجزء الثامن عشر', 'الجزء التاسع عشر', 'الجزء العشرون',
    'الجزء الحادي والعشرون', 'الجزء الثاني والعشرون', 'الجزء الثالث والعشرون',
    'الجزء الرابع والعشرون', 'الجزء الخامس والعشرون', 'الجزء السادس والعشرون',
    'الجزء السابع والعشرون', 'الجزء الثامن والعشرون', 'الجزء التاسع والعشرون',
    'الجزء الثلاثون',
  ];

  // Surahs in each juz (index = juz - 1, value = list of surah numbers)
  // (simplified: each surah belongs to the juz where it starts)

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
      if (mounted) {
        setState(() {
          _surahs   = list;
          _filtered = list;
          _loading  = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _filterSurahs(String q) {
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

  Color get _bg  => widget.nightMode ? const Color(0xFF1E1409) : MushafColors.pageBackground;
  Color get _tc  => widget.nightMode ? MushafColors.darkText    : MushafColors.textPrimary;
  Color get _gc  => MushafColors.headerGreen;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize:     0.5,
      maxChildSize:     0.97,
      expand: false,
      builder: (ctx, sc) => Container(
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(
            color: MushafColors.borderGold.withOpacity(0.4),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: Column(
          children: [
            // Handle
            const SizedBox(height: 10),
            Container(
              width: 44, height: 4,
              decoration: BoxDecoration(
                color: MushafColors.borderGold.withOpacity(0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),

            // Title
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('✦', style: TextStyle(color: MushafColors.borderGold, fontSize: 10)),
                const SizedBox(width: 8),
                Text(
                  'فهرس القرآن الكريم',
                  style: TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: _gc,
                  ),
                ),
                const SizedBox(width: 8),
                Text('✦', style: TextStyle(color: MushafColors.borderGold, fontSize: 10)),
              ],
            ),
            const SizedBox(height: 8),

            // Gold divider
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              color: MushafColors.borderGold.withOpacity(0.3),
            ),
            const SizedBox(height: 4),

            // Tabs
            TabBar(
              controller: _tabCtrl,
              indicatorColor: _gc,
              indicatorWeight: 2.5,
              labelColor: _gc,
              unselectedLabelColor: _tc.withOpacity(0.5),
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
                Tab(text: 'الأجزاء'),
                Tab(text: 'السور'),
              ],
            ),

            const SizedBox(height: 4),

            // Content
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildJuzTab(sc),
                  _buildSurahTab(sc),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Juz tab ─────────────────────────────────────────────────────
  Widget _buildJuzTab(ScrollController sc) {
    return ListView.builder(
      controller: sc,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: 30,
      itemBuilder: (_, i) {
        final juzNum    = i + 1;
        final startPage = kJuzPages[i];
        final endPage   = i < 29 ? kJuzPages[i + 1] - 1 : 604;

        // Surahs that start in this juz
        final juzSurahs = _surahs.where((s) =>
            s.page >= startPage && s.page <= endPage).toList();

        final isCurrentJuz = widget.currentPage >= startPage &&
            widget.currentPage <= endPage;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: isCurrentJuz
                ? MushafColors.headerGreen.withOpacity(0.06)
                : _bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCurrentJuz
                  ? MushafColors.headerGreen.withOpacity(0.4)
                  : MushafColors.borderGold.withOpacity(0.2),
              width: isCurrentJuz ? 1.5 : 0.8,
            ),
          ),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: isCurrentJuz,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              leading: _JuzBadge(number: juzNum, isActive: isCurrentJuz),
              title: Text(
                kJuzNames[i],
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isCurrentJuz ? _gc : _tc,
                ),
              ),
              subtitle: Text(
                'ص $startPage — ص $endPage',
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: _tc.withOpacity(0.5),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isCurrentJuz)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _gc.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _gc.withOpacity(0.4)),
                      ),
                      child: Text('أنت هنا',
                          style: TextStyle(
                            fontFamily: 'Cairo', fontSize: 8, color: _gc,
                          )),
                    ),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more,
                      color: _tc.withOpacity(0.4), size: 18),
                ],
              ),
              children: [
                // Surahs list within juz
                if (juzSurahs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('— جارٍ التحميل —',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 11,
                            color: _tc.withOpacity(0.4))),
                  )
                else
                  ...juzSurahs.map((s) => InkWell(
                    onTap: () => widget.onPageSelected(s.page),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                      child: Row(
                        children: [
                          // Surah number in diamond
                          _SurahDiamond(number: s.number),
                          const SizedBox(width: 12),
                          // Name
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  s.name,
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(
                                    fontFamily: 'Scheherazade',
                                    fontSize: 18,
                                    color: _tc,
                                  ),
                                ),
                                Text(
                                  '${s.ayahCount} آية • '
                                  '${s.revelationType.toLowerCase() == "meccan" ? "مكية" : "مدنية"}',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 9,
                                    color: _tc.withOpacity(0.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Page number
                          Column(
                            children: [
                              Text('ص',
                                  style: TextStyle(
                                    fontFamily: 'Cairo', fontSize: 8,
                                    color: _tc.withOpacity(0.4),
                                  )),
                              Text(
                                '${s.page}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: _gc,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )),

                // Go to juz button
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _gc,
                      side: BorderSide(color: _gc.withOpacity(0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => widget.onPageSelected(startPage),
                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                    label: Text(
                      'الانتقال إلى بداية الجزء $juzNum',
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Surah tab ────────────────────────────────────────────────────
  Widget _buildSurahTab(ScrollController sc) {
    return Column(
      children: [
        // Search bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              hintText: 'ابحث عن سورة...',
              hintTextDirection: TextDirection.rtl,
              hintStyle: TextStyle(fontFamily: 'Cairo', fontSize: 13,
                  color: _tc.withOpacity(0.4)),
              filled: true,
              fillColor: widget.nightMode
                  ? const Color(0xFF2A1F10)
                  : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: MushafColors.borderGold.withOpacity(0.3),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: MushafColors.borderGold.withOpacity(0.3),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: MushafColors.headerGreen, width: 1.5,
                ),
              ),
              prefixIcon: const Icon(Icons.search_rounded,
                  color: MushafColors.headerGreen, size: 20),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16, vertical: 12),
            ),
            style: TextStyle(fontFamily: 'Cairo', color: _tc),
            onChanged: _filterSurahs,
          ),
        ),

        // Count
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                '${_filtered.length} سورة',
                style: TextStyle(
                  fontFamily: 'Cairo', fontSize: 11,
                  color: _tc.withOpacity(0.4),
                ),
              ),
            ],
          ),
        ),

        if (_loading)
          const Expanded(
            child: Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
                strokeWidth: 2,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              controller: sc,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _filtered.length,
              itemBuilder: (_, i) => _buildSurahTile(_filtered[i]),
            ),
          ),
      ],
    );
  }

  Widget _buildSurahTile(SurahInfo s) {
    final isMeccan = s.revelationType.toLowerCase() == 'meccan' ||
                     s.revelationType == 'مكية';
    final isCurrent = widget.currentPage == s.page;

    return InkWell(
      onTap: () => widget.onPageSelected(s.page),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isCurrent
              ? _gc.withOpacity(0.06)
              : widget.nightMode
                  ? const Color(0xFF2A1F10).withOpacity(0.5)
                  : Colors.white.withOpacity(0.7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isCurrent
                ? _gc.withOpacity(0.4)
                : MushafColors.borderGold.withOpacity(0.15),
            width: isCurrent ? 1.5 : 0.7,
          ),
        ),
        child: Row(
          children: [
            // Diamond number
            _SurahDiamond(number: s.number),
            const SizedBox(width: 12),

            // Surah info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    s.name,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'Scheherazade',
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: _tc,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        s.nameEn,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10,
                          color: _tc.withOpacity(0.45),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('•',
                          style: TextStyle(
                              color: _tc.withOpacity(0.3), fontSize: 8)),
                      const SizedBox(width: 6),
                      Text(
                        '${s.ayahCount} آية',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10,
                          color: _tc.withOpacity(0.5),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: isMeccan
                              ? MushafColors.accentGoldBg
                              : _gc.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: isMeccan
                                ? MushafColors.borderGold.withOpacity(0.5)
                                : _gc.withOpacity(0.3),
                          ),
                        ),
                        child: Text(
                          isMeccan ? 'مكية' : 'مدنية',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 8,
                            color: isMeccan
                                ? MushafColors.borderGold
                                : _gc,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            // Page number
            Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('صفحة',
                    style: TextStyle(
                      fontFamily: 'Cairo', fontSize: 8,
                      color: _tc.withOpacity(0.4),
                    )),
                Text(
                  '${s.page}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: _gc,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// JUZ BADGE — Circular badge with juz number
// ═══════════════════════════════════════════════════════════════════
class _JuzBadge extends StatelessWidget {
  final int  number;
  final bool isActive;
  const _JuzBadge({required this.number, required this.isActive});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42, height: 42,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end:   Alignment.bottomRight,
          colors: isActive
              ? [MushafColors.headerGreen, MushafColors.headerGreenDark]
              : [MushafColors.borderGold.withOpacity(0.2),
                 MushafColors.borderGold.withOpacity(0.1)],
        ),
        border: Border.all(
          color: isActive ? MushafColors.headerGreen : MushafColors.borderGold,
          width: 1.5,
        ),
        boxShadow: isActive
            ? [BoxShadow(
                color: MushafColors.headerGreen.withOpacity(0.3),
                blurRadius: 8,
              )]
            : null,
      ),
      child: Center(
        child: Text(
          _toAr(number),
          style: TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: isActive ? Colors.white : MushafColors.borderGold,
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
// SURAH DIAMOND — Traditional diamond-shaped number badge
// ═══════════════════════════════════════════════════════════════════
class _SurahDiamond extends StatelessWidget {
  final int number;
  const _SurahDiamond({required this.number});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 38, height: 38,
      child: CustomPaint(painter: _DiamondPainter(number: number)),
    );
  }
}

class _DiamondPainter extends CustomPainter {
  final int number;
  _DiamondPainter({required this.number});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;
    final r  = math.min(size.width, size.height) / 2 - 1;

    // Diamond shape
    final path = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.7, cy)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.7, cy)
      ..close();

    canvas.drawPath(path,
        Paint()
          ..color = MushafColors.accentGoldBg
          ..style = PaintingStyle.fill);
    canvas.drawPath(path,
        Paint()
          ..color = MushafColors.borderGold.withOpacity(0.6)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke);

    // Number
    final tp = TextPainter(
      text: TextSpan(
        text: '$number',
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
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
// TAFSIR PANEL
// ═══════════════════════════════════════════════════════════════════
class _TafsirPanel extends StatefulWidget {
  final int  surahNumber;
  final int  ayahNumber;
  final bool nightMode;

  const _TafsirPanel({
    required this.surahNumber,
    required this.ayahNumber,
    required this.nightMode,
  });

  @override
  State<_TafsirPanel> createState() => _TafsirPanelState();
}

class _TafsirPanelState extends State<_TafsirPanel> {
  String _arabicText  = '';
  String _translation = '';
  String _surahName   = '';
  bool   _loading     = true;
  String _error       = '';
  int    _currentAyah = 1;

  @override
  void initState() {
    super.initState();
    _currentAyah = widget.ayahNumber;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() { _loading = true; _error = ''; });
    try {
      final data = await apiV2.getAyah(widget.surahNumber, _currentAyah);
      final name = await apiV2.getSurahNameOnly(widget.surahNumber);
      String trans = '';
      try {
        trans = await apiV2.getAyahTranslation(widget.surahNumber, _currentAyah);
      } catch (_) {
        trans = _fallback(widget.surahNumber, _currentAyah);
      }
      if (mounted) {
        setState(() {
          _arabicText = data.text;
          _translation = trans;
          _surahName  = name;
          _loading    = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'تعذر تحميل البيانات'; });
    }
  }

  String _fallback(int surah, int ayah) {
    if (surah == 1) {
      const t = [
        'In the name of Allah, the Entirely Merciful, the Especially Merciful.',
        '[All] praise is [due] to Allah, Lord of the worlds —',
        'The Entirely Merciful, the Especially Merciful,',
        'Sovereign of the Day of Recompense.',
        'It is You we worship and You we ask for help.',
        'Guide us to the straight path —',
        'The path of those upon whom You have bestowed favor.',
      ];
      if (ayah >= 1 && ayah <= 7) return t[ayah - 1];
    }
    return '';
  }

  Color get _bg => widget.nightMode ? const Color(0xFF1A1209) : MushafColors.pageBackground;
  Color get _tc => widget.nightMode ? MushafColors.darkText   : MushafColors.textPrimary;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, sc) => Container(
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(color: MushafColors.borderGold.withOpacity(0.4)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 44, height: 4,
              decoration: BoxDecoration(
                color: MushafColors.borderGold.withOpacity(0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.navigate_next_rounded,
                        color: MushafColors.headerGreen, size: 28),
                    onPressed: _currentAyah > 1
                        ? () { setState(() => _currentAyah--); _loadData(); }
                        : null,
                  ),
                  Expanded(
                    child: Text(
                      _surahName.isNotEmpty
                          ? '$_surahName — آية $_currentAyah'
                          : 'آية $_currentAyah',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'Scheherazade', fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: MushafColors.headerGreen,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.navigate_before_rounded,
                        color: MushafColors.headerGreen, size: 28),
                    onPressed: () { setState(() => _currentAyah++); _loadData(); },
                  ),
                ],
              ),
            ),
            Divider(color: MushafColors.borderGold.withOpacity(0.3)),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
                        strokeWidth: 2,
                      ),
                    )
                  : _error.isNotEmpty
                      ? Center(child: Text(_error,
                          style: TextStyle(fontFamily: 'Cairo', color: _tc)))
                      : ListView(
                          controller: sc,
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                          children: [
                            // Arabic text
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: widget.nightMode
                                    ? const Color(0xFF2A1F10)
                                    : const Color(0xFFFFF8E7),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: MushafColors.borderGold.withOpacity(0.4),
                                ),
                              ),
                              child: Text(
                                _arabicText,
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontFamily: 'Scheherazade',
                                  fontSize: 24,
                                  height: 2.0,
                                  color: _tc,
                                ),
                              ),
                            ),

                            const SizedBox(height: 16),

                            if (_translation.isNotEmpty) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: MushafColors.headerGreen.withOpacity(0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: MushafColors.headerGreen.withOpacity(0.2),
                                  ),
                                ),
                                child: Text(
                                  _translation,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                    height: 1.7,
                                    color: _tc,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],

                            // Actions
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: MushafColors.headerGreen,
                                      side: const BorderSide(color: MushafColors.headerGreen),
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context);
                                      Navigator.pushNamed(context, '/recitation',
                                          arguments: {
                                            'surah': widget.surahNumber,
                                            'ayah':  _currentAyah,
                                          });
                                    },
                                    icon: const Icon(Icons.mic_rounded, size: 16),
                                    label: const Text('تلاوة',
                                        style: TextStyle(fontFamily: 'Cairo')),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: MushafColors.headerGreen,
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context);
                                      Navigator.pushNamed(context, '/memorize',
                                          arguments: {
                                            'surah':     widget.surahNumber,
                                            'ayahStart': _currentAyah,
                                            'ayahEnd':   _currentAyah,
                                          });
                                    },
                                    icon: const Icon(Icons.psychology_rounded,
                                        color: Colors.white, size: 16),
                                    label: const Text('حفظ',
                                        style: TextStyle(
                                            fontFamily: 'Cairo',
                                            color: Colors.white)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
