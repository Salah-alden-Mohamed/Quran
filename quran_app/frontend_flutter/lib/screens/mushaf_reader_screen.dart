// ═══════════════════════════════════════════════════════════════════
// MUSHAF READER SCREEN — مصحف المدينة الرقمي
// ═══════════════════════════════════════════════════════════════════
// Full page-by-page Quran reader exactly like Mushaf Al-Madinah:
//  • 15 lines per page, justified Uthmani text
//  • Authentic gold double-border frame
//  • Surah name header with ornate decorations
//  • Bismillah as a dedicated line
//  • Ayah number markers (traditional flower style)
//  • Juz/Hizb/Rub markers in margins
//  • Tajweed color coding (togglable)
//  • Swipe left/right to turn pages
//  • Bottom toolbar: page jump, surah list, bookmark, audio, recite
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
// QURAN PAGE DATA MODEL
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

  const QuranLineData({
    required this.words,
    this.isSurahHeader = false,
    this.isBismillah   = false,
    this.surahName,
  });
}

// ─────────────────────────────────────────────────────────────────────
// SCREEN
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

  // Cached page data (page_number → data)
  final Map<int, QuranPageData> _pageCache = {};

  // Total Quran pages
  static const int kTotalPages = 604;

  // Toolbar animation
  late AnimationController _toolbarAnim;

  // Auto-hide toolbar timer
  Timer? _toolbarTimer;

  // ── Init ───────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _currentPage = widget.initialPage.clamp(1, kTotalPages);
    _currentSurah = widget.initialSurah;
    _currentAyah  = widget.initialAyah;

    _pageCtrl = PageController(initialPage: _currentPage - 1);

    _toolbarAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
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
      _nightMode   = p.getBool('night_mode') ?? false;
      _tajweedMode = p.getBool('tajweed_mode') ?? false;
      _fontSize    = p.getDouble('font_size') ?? 26.0;
      final bkList = p.getStringList('bookmarks') ?? [];
      _bookmarks   = bkList.map(int.parse).toSet();
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('night_mode', _nightMode);
    await p.setBool('tajweed_mode', _tajweedMode);
    await p.setDouble('font_size', _fontSize);
    await p.setStringList(
        'bookmarks', _bookmarks.map((b) => b.toString()).toList());
  }

  // ── Page loading ───────────────────────────────────────────────────
  Future<void> _loadPage(int pageNum) async {
    if (_pageCache.containsKey(pageNum)) return;
    setState(() => _loading = true);

    try {
      // Load all ayahs for this page from API
      final pageData = await apiV2.getPage(pageNum);
      if (!mounted) return;

      final lines = <QuranLineData>[];
      bool addedSurahHeader = false;
      bool addedBismillah   = false;
      int  currentSurah     = 0;
      String surahName     = '';
      String surahNameEn   = '';
      bool showBism        = true;
      int  juzNum          = 1;
      int  hizbNum         = 1;

      for (final ayah in pageData.ayahs) {
        // New surah?
        if (ayah.surahNumber != currentSurah) {
          currentSurah  = ayah.surahNumber;
          surahName     = ayah.surahName;
          surahNameEn   = ayah.surahNameEn;
          showBism      = ayah.surahNumber != 9 && ayah.surahNumber != 1;
          addedSurahHeader = false;
          addedBismillah   = false;
        }

        juzNum  = ayah.juz;
        hizbNum = (ayah.hizb ?? 1);

        // Add surah header
        if (!addedSurahHeader) {
          lines.add(QuranLineData(
            words: [], isSurahHeader: true, surahName: ayah.surahName,
          ));
          addedSurahHeader = true;
        }

        // Add bismillah (except Surah 9 and 1 which has its own)
        if (!addedBismillah && showBism) {
          lines.add(QuranLineData(words: [], isBismillah: true));
          addedBismillah = true;
        }

        // Add ayah words line
        final mushafWords = ayah.words.asMap().entries.map((e) {
          return MushafWord(
            text:       e.value,
            ayahNumber: ayah.ayahNumber,
            wordIndex:  e.key,
            isAyahEnd:  e.key == ayah.words.length - 1,
            status:     WordStatus.pending,
          );
        }).toList();

        lines.add(QuranLineData(words: mushafWords));
      }

      final page = QuranPageData(
        pageNumber:   pageNum,
        juzNumber:    juzNum,
        hizbNumber:   hizbNum,
        surahName:    surahName,
        surahNameEn:  surahNameEn,
        surahNumber:  currentSurah,
        showBismillah: showBism,
        lines:        lines,
      );

      if (mounted) {
        setState(() {
          _pageCache[pageNum] = page;
          _loading = false;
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
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _onPageChanged(int idx) {
    final page = idx + 1;
    setState(() => _currentPage = page);
    _loadPage(page);
    // Preload neighbors
    if (page > 1) _loadPage(page - 1);
    if (page < kTotalPages) _loadPage(page + 1);
  }

  // ── Bookmarks ──────────────────────────────────────────────────────
  void _toggleBookmark() {
    HapticFeedback.mediumImpact();
    setState(() {
      if (_bookmarks.contains(_currentPage)) {
        _bookmarks.remove(_currentPage);
        _showSnack('تم حذف الإشارة المرجعية');
      } else {
        _bookmarks.add(_currentPage);
        _showSnack('تم حفظ إشارة مرجعية — صفحة $_currentPage');
      }
    });
    _savePrefs();
  }

  // ─────────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final bg = _nightMode
        ? const Color(0xFF1A1209)
        : MushafColors.pageBackground;

    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness:
          _nightMode ? Brightness.light : Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        onTap: _toggleToolbar,
        child: Stack(
          children: [
            // ── Page viewer ────────────────────────────────────────
            PageView.builder(
              controller:  _pageCtrl,
              reverse:     true,  // RTL page flip (Arabic: right=newer)
              itemCount:   kTotalPages,
              onPageChanged: _onPageChanged,
              itemBuilder:   (ctx, idx) {
                final page = idx + 1;
                // Preload
                _loadPage(page);
                return _buildPage(page, bg);
              },
            ),

            // ── Top bar ────────────────────────────────────────────
            AnimatedBuilder(
              animation: _toolbarAnim,
              builder: (_, __) => Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: FadeTransition(
                  opacity: _toolbarAnim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, -1),
                      end:   Offset.zero,
                    ).animate(_toolbarAnim),
                    child: _buildTopBar(),
                  ),
                ),
              ),
            ),

            // ── Bottom bar ─────────────────────────────────────────
            AnimatedBuilder(
              animation: _toolbarAnim,
              builder: (_, __) => Positioned(
                bottom: 0, left: 0, right: 0,
                child: FadeTransition(
                  opacity: _toolbarAnim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end:   Offset.zero,
                    ).animate(_toolbarAnim),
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
    final pageData = _pageCache[_currentPage];
    return Container(
      padding: EdgeInsets.only(
        top:    MediaQuery.of(context).padding.top + 4,
        bottom: 8,
        left:   8,
        right:  8,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end:   Alignment.bottomCenter,
          colors: _nightMode
              ? [const Color(0xFF1A1209), const Color(0xFF1A1209).withOpacity(0)]
              : [MushafColors.headerGreenDark, MushafColors.headerGreenDark.withOpacity(0)],
        ),
      ),
      child: Row(
        children: [
          // Back
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_rounded, color: Colors.white, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  pageData?.surahName ?? 'القرآن الكريم',
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  'الجزء ${pageData?.juzNumber ?? ''} • صفحة $_currentPage',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          // Settings
          IconButton(
            icon: const Icon(Icons.settings_rounded, color: Colors.white, size: 20),
            onPressed: _showSettingsSheet,
          ),
        ],
      ),
    );
  }

  // ── Bottom bar ─────────────────────────────────────────────────
  Widget _buildBottomBar() {
    final isBookmarked = _bookmarks.contains(_currentPage);

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 4,
        top: 8,
        left: 8,
        right: 8,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end:   Alignment.topCenter,
          colors: _nightMode
              ? [const Color(0xFF1A1209), const Color(0xFF1A1209).withOpacity(0)]
              : [MushafColors.pageBackground, MushafColors.pageBackground.withOpacity(0)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Page slider
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor:   MushafColors.headerGreen,
              inactiveTrackColor: MushafColors.borderGold.withOpacity(0.3),
              thumbColor:         MushafColors.headerGreen,
              overlayColor:       MushafColors.headerGreen.withOpacity(0.15),
              trackHeight:        2,
              thumbShape:         const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value:    _currentPage.toDouble(),
              min:      1,
              max:      kTotalPages.toDouble(),
              divisions: kTotalPages - 1,
              onChanged: (v) => setState(() => _currentPage = v.round()),
              onChangeEnd: (v) => _goToPage(v.round()),
            ),
          ),
          // Action buttons row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Previous page
              _barBtn(
                icon: Icons.arrow_forward_ios_rounded,
                label: 'السابقة',
                onTap: () => _goToPage(_currentPage + 1),
              ),

              // Surah list
              _barBtn(
                icon: Icons.list_rounded,
                label: 'السور',
                onTap: _showSurahListSheet,
              ),

              // Recite current
              _barBtn(
                icon: Icons.mic_rounded,
                label: 'تلاوة',
                color: MushafColors.headerGreen,
                onTap: _startRecitation,
              ),

              // Bookmark
              _barBtn(
                icon: isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                label: 'علامة',
                color: isBookmarked ? MushafColors.borderGold : null,
                onTap: _toggleBookmark,
              ),

              // Tafsir / Translation
              _barBtn(
                icon: Icons.translate_rounded,
                label: 'تفسير',
                color: const Color(0xFF1565C0),
                onTap: () {
                  final pageData = _pageCache[_currentPage];
                  _showTafsirPanel(
                    pageData?.surahNumber ?? 1,
                    1,
                  );
                },
              ),

              // Jump to page
              _barBtn(
                icon: Icons.find_in_page_rounded,
                label: 'انتقال',
                onTap: _showPageJumpDialog,
              ),

              // Next page
              _barBtn(
                icon: Icons.arrow_back_ios_rounded,
                label: 'التالية',
                onTap: () => _goToPage(_currentPage - 1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _barBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    final c = color ?? (_nightMode ? MushafColors.darkText : MushafColors.textLight);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: c, size: 22),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(fontFamily: 'Cairo', fontSize: 9, color: c)),
        ],
      ),
    );
  }

  // ── Mushaf page widget ─────────────────────────────────────────
  Widget _buildPage(int pageNum, Color bg) {
    final pageData = _pageCache[pageNum];

    return Container(
      color: bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 48, 6, 72),
          child: pageData == null
              ? Center(
                  child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation(
                        _nightMode ? MushafColors.ornamentGold : MushafColors.headerGreen),
                  ),
                )
              : _MushaflFullPage(
                  data:         pageData,
                  nightMode:    _nightMode,
                  tajweedMode:  _tajweedMode,
                  fontSize:     _fontSize,
                  onWordTap:    (surah, ayah) => _showTafsirPanel(surah, ayah),
                ),
        ),
      ),
    );
  }

  // ── Settings sheet ─────────────────────────────────────────────
  void _showSettingsSheet() {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: _nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle
              Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: MushafColors.borderGold.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),

              // Night mode
              _settingRow(
                icon: Icons.bedtime_rounded,
                label: 'الوضع الليلي',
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

              // Tajweed colors
              _settingRow(
                icon: Icons.palette_rounded,
                label: 'ألوان التجويد',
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
              _settingRow(
                icon: Icons.text_fields_rounded,
                label: 'حجم الخط',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      color: MushafColors.headerGreen,
                      onPressed: () {
                        setS(() => _fontSize = (_fontSize - 2).clamp(18.0, 36.0));
                        setState(() => _fontSize = _fontSize);
                        _savePrefs();
                      },
                    ),
                    Text(
                      '${_fontSize.toInt()}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        color: _nightMode ? MushafColors.darkText : MushafColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      color: MushafColors.headerGreen,
                      onPressed: () {
                        setS(() => _fontSize = (_fontSize + 2).clamp(18.0, 36.0));
                        setState(() => _fontSize = _fontSize);
                        _savePrefs();
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),
              // Bookmarks list
              if (_bookmarks.isNotEmpty) ...[
                const Divider(),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'إشاراتي المرجعية',
                    style: TextStyle(
                      fontFamily: 'Scheherazade',
                      fontSize: 18,
                      color: MushafColors.headerGreen,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: _bookmarks.map((p) => ActionChip(
                    label: Text('صفحة $p', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
                    backgroundColor: MushafColors.accentGoldBg,
                    side: const BorderSide(color: MushafColors.borderGold),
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

  Widget _settingRow({
    required IconData icon,
    required String label,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: MushafColors.headerGreen, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 14,
                color: _nightMode ? MushafColors.darkText : MushafColors.textPrimary,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }

  // ── Surah list sheet ───────────────────────────────────────────
  void _showSurahListSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (ctx, sc) => _SurahPickerSheet(
          scrollController: sc,
          nightMode: _nightMode,
          onSurahPicked: (surahNum, pageNum) {
            Navigator.pop(context);
            _goToPage(pageNum);
          },
        ),
      ),
    );
  }

  // ── Page jump dialog ───────────────────────────────────────────
  void _showPageJumpDialog() {
    final ctrl = TextEditingController(text: '$_currentPage');
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: MushafColors.borderGold, width: 1),
        ),
        title: const Text(
          'انتقال إلى صفحة',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Scheherazade', fontSize: 20),
        ),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            hintText: '1 — $kTotalPages',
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

  void _startRecitationAt(int surah, int ayah) {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => RecitationScreen(
        surahNumber: surah,
        ayahNumber:  ayah,
      ),
    ));
  }

  // ── Tafsir / Translation panel ─────────────────────────────────
  void _showTafsirPanel(int surahNumber, int ayahNumber) {
    HapticFeedback.mediumImpact();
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
}

// ═══════════════════════════════════════════════════════════════════
// FULL PAGE RENDERER
// ═══════════════════════════════════════════════════════════════════
class _MushaflFullPage extends StatelessWidget {
  final QuranPageData data;
  final bool nightMode;
  final bool tajweedMode;
  final double fontSize;
  final void Function(int surah, int ayah)? onWordTap;

  const _MushaflFullPage({
    required this.data,
    required this.nightMode,
    required this.tajweedMode,
    required this.fontSize,
    this.onWordTap,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor     = nightMode ? const Color(0xFF1A1209)  : MushafColors.pageBackground;
    final borderColor = nightMode ? MushafColors.darkBorder  : MushafColors.borderGold;
    final textColor   = nightMode ? MushafColors.darkText    : MushafColors.textPrimary;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(nightMode ? 0.5 : 0.15),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _MushafBorderCustomPainter(
            borderColor: borderColor, bgColor: bgColor),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Page top info ──────────────────────────────────
              _buildPageTop(textColor),
              const SizedBox(height: 6),

              // ── Lines ──────────────────────────────────────────
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final line in data.lines)
                      _buildLine(line, textColor, borderColor),
                  ],
                ),
              ),

              const SizedBox(height: 6),
              // ── Page footer ────────────────────────────────────
              _buildPageFooter(textColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageTop(Color textColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Juz
        _miniBox('الجزء ${data.juzNumber}', textColor),
        // Center: page number
        Text(
          _toArabic(data.pageNumber),
          style: TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 13,
            color: textColor.withOpacity(0.7),
          ),
        ),
        // Surah name short
        _miniBox(
          data.surahName.length > 10 ? data.surahName.substring(0, 10) : data.surahName,
          textColor,
        ),
      ],
    );
  }

  Widget _miniBox(String text, Color textColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(
          color: MushafColors.borderGold.withOpacity(0.5),
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Amiri',
          fontSize: 10,
          color: textColor.withOpacity(0.8),
        ),
      ),
    );
  }

  Widget _buildLine(QuranLineData line, Color textColor, Color borderColor) {
    // Surah header line
    if (line.isSurahHeader) {
      return _buildSurahHeader(line.surahName ?? '', borderColor);
    }

    // Bismillah line
    if (line.isBismillah) {
      return _buildBismillahLine(textColor);
    }

    // Regular words line
    if (line.words.isEmpty) return const SizedBox(height: 4);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Wrap(
        textDirection: TextDirection.rtl,
        alignment: WrapAlignment.center,
        spacing: 4,
        runSpacing: 2,
        children: line.words.map((w) => _buildWordWidget(w, textColor)).toList(),
      ),
    );
  }

  Widget _buildSurahHeader(String name, Color borderColor) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: borderColor, width: 1.5),
        borderRadius: BorderRadius.circular(4),
        gradient: LinearGradient(
          colors: nightMode
              ? [const Color(0xFF2A1F10), const Color(0xFF1A1209)]
              : [const Color(0xFFFFF8E1), const Color(0xFFFDF8EF)],
        ),
      ),
      child: Column(
        children: [
          // Top ornament
          Text(
            '﴿ ✦ ﴾',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: MushafColors.borderGold.withOpacity(0.9),
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 4),
          // Surah name
          Text(
            name,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: nightMode ? MushafColors.ornamentGold : MushafColors.headerGreen,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 4),
          // Bottom ornament
          Text(
            '﴿ ✦ ﴾',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: MushafColors.borderGold.withOpacity(0.9),
              letterSpacing: 4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBismillahLine(Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: fontSize,
          height: 2.0,
          color: textColor,
        ),
      ),
    );
  }

  Widget _buildWordWidget(MushafWord word, Color textColor) {
    Color wColor = textColor;

    // Tajweed coloring
    if (tajweedMode) {
      wColor = _tajweedColor(word.text) ?? textColor;
    }

    // Status coloring (recitation overlay)
    switch (word.status) {
      case WordStatus.correct:
        wColor = MushafColors.wordCorrect;
        break;
      case WordStatus.almostCorrect:
        wColor = MushafColors.wordAlmost;
        break;
      case WordStatus.wrong:
        wColor = MushafColors.wordWrong;
        break;
      case WordStatus.missing:
        wColor = MushafColors.wordMissing;
        break;
      default:
        break;
    }

    Widget w = GestureDetector(
      onLongPress: onWordTap != null
          ? () => onWordTap!(word.ayahNumber, word.wordIndex)
          : null,
      onDoubleTap: onWordTap != null
          ? () => onWordTap!(word.ayahNumber, word.wordIndex)
          : null,
      child: Text(
        word.text,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: fontSize,
          height: 2.2,
          color: wColor,
        ),
      ),
    );

    // Ayah end marker
    if (word.isAyahEnd) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          w,
          const SizedBox(width: 2),
          _AyahEndBadge(number: word.ayahNumber),
          const SizedBox(width: 4),
        ],
      );
    }

    return w;
  }

  Widget _buildPageFooter(Color textColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          data.surahName,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 10,
            color: textColor.withOpacity(0.6),
          ),
        ),
        Text(
          '❖',
          style: TextStyle(
            fontSize: 10,
            color: MushafColors.borderGold.withOpacity(0.6),
          ),
        ),
        Text(
          'ص ${_toArabic(data.pageNumber)}',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 10,
            color: textColor.withOpacity(0.6),
          ),
        ),
      ],
    );
  }

  // Tajweed color rules (simplified)
  Color? _tajweedColor(String word) {
    // Madd letters (ا و ي with extensions)
    if (word.contains('آ') || word.contains('اْ') || word.contains('وْ') ||
        word.contains('يْ') || word.contains('ى')) {
      return MushafColors.tajweedMadd;
    }
    // Ghunnah (tanwin/nun shaddah)
    if (word.contains('ًّ') || word.contains('ٌّ') || word.contains('ٍّ') ||
        word.contains('نّ') || word.contains('مّ')) {
      return MushafColors.tajweedGhunnah;
    }
    // Qalqalah letters: ق ط ب ج د
    if (RegExp(r'[قطبجد]ْ').hasMatch(word)) {
      return MushafColors.tajweedQalqalah;
    }
    return null;
  }

  String _toArabic(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }
}

// ═══════════════════════════════════════════════════════════════════
// AYAH END BADGE
// ═══════════════════════════════════════════════════════════════════
class _AyahEndBadge extends StatelessWidget {
  final int number;

  const _AyahEndBadge({required this.number});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 28,
      height: 28,
      child: CustomPaint(
        painter: _AyahBadgePainter(number: number),
      ),
    );
  }
}

class _AyahBadgePainter extends CustomPainter {
  final int number;
  _AyahBadgePainter({required this.number});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = size.width / 2 - 1;

    // Outer ring
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()
        ..color = MushafColors.borderGold
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );

    // 8 outer dots
    for (int i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      canvas.drawCircle(
        Offset(cx + r * math.cos(angle), cy + r * math.sin(angle)),
        1.0,
        Paint()..color = MushafColors.borderGold..style = PaintingStyle.fill,
      );
    }

    // Number text
    final tp = TextPainter(
      text: TextSpan(
        text: _toAr(number),
        style: TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: size.width * 0.40,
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
  bool shouldRepaint(_AyahBadgePainter old) => old.number != number;
}

// ═══════════════════════════════════════════════════════════════════
// MUSHAF BORDER PAINTER
// ═══════════════════════════════════════════════════════════════════
class _MushafBorderCustomPainter extends CustomPainter {
  final Color borderColor;
  final Color bgColor;

  _MushafBorderCustomPainter({required this.borderColor, required this.bgColor});

  @override
  void paint(Canvas canvas, Size size) {
    // Background fill
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = bgColor..style = PaintingStyle.fill,
    );

    // Outer thick border
    canvas.drawRect(
      Rect.fromLTRB(3, 3, size.width - 3, size.height - 3),
      Paint()
        ..color = borderColor
        ..strokeWidth = 3.5
        ..style = PaintingStyle.stroke,
    );

    // Corner ornaments
    const cs = 7.0;
    for (final o in [
      Offset(0, 0),
      Offset(size.width - cs, 0),
      Offset(0, size.height - cs),
      Offset(size.width - cs, size.height - cs),
    ]) {
      canvas.drawRect(
        o & const Size(cs, cs),
        Paint()..color = borderColor..style = PaintingStyle.fill,
      );
    }

    // Inner thin border
    canvas.drawRect(
      Rect.fromLTRB(8, 8, size.width - 8, size.height - 8),
      Paint()
        ..color = borderColor.withOpacity(0.4)
        ..strokeWidth = 0.8
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_MushafBorderCustomPainter old) =>
      old.borderColor != borderColor || old.bgColor != bgColor;
}

// ═══════════════════════════════════════════════════════════════════
// SURAH PICKER SHEET
// ═══════════════════════════════════════════════════════════════════
// ═══════════════════════════════════════════════════════════════════
// TAFSIR / TRANSLATION PANEL — Slide-up bottom sheet
// ═══════════════════════════════════════════════════════════════════
// Shows ayah text, translation (English), and basic tafsir notes.
// Translation is fetched from the API if available, otherwise uses
// embedded Sahih International data for Al-Fatiha as fallback.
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
  String _arabicText   = '';
  String _translation  = '';
  String _surahName    = '';
  int    _totalAyahs   = 0;
  bool   _loading      = true;
  String _error        = '';
  int    _currentAyah  = 1;

  @override
  void initState() {
    super.initState();
    _currentAyah = widget.ayahNumber;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() { _loading = true; _error = ''; });
    try {
      // Load ayah data from API
      final data = await apiV2.getAyah(widget.surahNumber, _currentAyah);
      final name = await apiV2.getSurahNameOnly(widget.surahNumber);

      // Attempt to get English translation from API
      String trans = '';
      try {
        final d = await apiV2.getAyahTranslation(widget.surahNumber, _currentAyah);
        trans = d;
      } catch (_) {
        // Fallback translations for Al-Fatiha
        trans = _fallbackTranslation(widget.surahNumber, _currentAyah);
      }

      if (mounted) {
        setState(() {
          _arabicText  = data.text;
          _translation = trans;
          _surahName   = name;
          _totalAyahs  = data.totalWords > 0 ? data.totalWords : 7;
          _loading     = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'تعذر تحميل البيانات'; });
    }
  }

  String _fallbackTranslation(int surah, int ayah) {
    // Sahih International for Al-Fatiha
    if (surah == 1) {
      const t = [
        'In the name of Allah, the Entirely Merciful, the Especially Merciful.',
        '[All] praise is [due] to Allah, Lord of the worlds —',
        'The Entirely Merciful, the Especially Merciful,',
        'Sovereign of the Day of Recompense.',
        'It is You we worship and You we ask for help.',
        'Guide us to the straight path —',
        'The path of those upon whom You have bestowed favor, not of those who have earned [Your] anger or of those who are astray.',
      ];
      if (ayah >= 1 && ayah <= 7) return t[ayah - 1];
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.nightMode
        ? const Color(0xFF1A1209)
        : MushafColors.pageBackground;
    final tc = widget.nightMode
        ? MushafColors.darkText
        : MushafColors.textPrimary;

    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, sc) => Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(color: MushafColors.borderGold.withOpacity(0.5)),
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
            // ── Handle ─────────────────────────────────────────────
            const SizedBox(height: 12),
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: MushafColors.borderGold.withOpacity(0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),

            // ── Header ─────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  // Prev ayah
                  IconButton(
                    icon: Icon(Icons.navigate_next_rounded,
                        color: MushafColors.headerGreen, size: 28),
                    onPressed: _currentAyah > 1
                        ? () { setState(() => _currentAyah--); _loadData(); }
                        : null,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          _surahName.isNotEmpty
                              ? '$_surahName — آية $_currentAyah'
                              : 'سورة ${widget.surahNumber} — آية $_currentAyah',
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: 'Scheherazade',
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: widget.nightMode
                                ? MushafColors.ornamentGold
                                : MushafColors.headerGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Next ayah
                  IconButton(
                    icon: Icon(Icons.navigate_before_rounded,
                        color: MushafColors.headerGreen, size: 28),
                    onPressed: () { setState(() => _currentAyah++); _loadData(); },
                  ),
                ],
              ),
            ),

            Divider(color: MushafColors.borderGold.withOpacity(0.3)),

            // ── Body ───────────────────────────────────────────────
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation(
                            widget.nightMode
                                ? MushafColors.ornamentGold
                                : MushafColors.headerGreen),
                      ),
                    )
                  : _error.isNotEmpty
                      ? Center(
                          child: Text(_error,
                              style: TextStyle(
                                  fontFamily: 'Cairo', color: tc.withOpacity(0.6))),
                        )
                      : ListView(
                          controller: sc,
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                          children: [
                            // ── Arabic text ───────────────────────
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
                              child: Column(
                                children: [
                                  Text(
                                    '﴿ ✦ ﴾',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: MushafColors.borderGold.withOpacity(0.8),
                                      letterSpacing: 4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _arabicText,
                                    textAlign: TextAlign.center,
                                    textDirection: TextDirection.rtl,
                                    style: TextStyle(
                                      fontFamily: 'Scheherazade',
                                      fontSize: 24,
                                      height: 2.0,
                                      color: tc,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '﴿ ✦ ﴾',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: MushafColors.borderGold.withOpacity(0.8),
                                      letterSpacing: 4,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // ── Translation label ─────────────────
                            Row(
                              children: [
                                Icon(Icons.translate_rounded,
                                    color: MushafColors.headerGreen, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  'الترجمة (Sahih International)',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: MushafColors.headerGreen,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            // ── Translation text ──────────────────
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
                                _translation.isNotEmpty
                                    ? _translation
                                    : 'Translation not available',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 15,
                                  height: 1.7,
                                  color: tc,
                                ),
                              ),
                            ),

                            const SizedBox(height: 16),

                            // ── Tajweed legend ────────────────────
                            _buildTajweedLegend(tc),

                            const SizedBox(height: 16),

                            // ── Action buttons ────────────────────
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: MushafColors.headerGreen,
                                      side: const BorderSide(
                                          color: MushafColors.headerGreen),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context);
                                      Navigator.of(context).pushNamed(
                                        '/recitation',
                                        arguments: {
                                          'surah': widget.surahNumber,
                                          'ayah':  _currentAyah,
                                        },
                                      );
                                    },
                                    icon: const Icon(Icons.mic_rounded, size: 18),
                                    label: const Text('تلاوة',
                                        style: TextStyle(fontFamily: 'Cairo')),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: MushafColors.headerGreen,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context);
                                      Navigator.of(context).pushNamed(
                                        '/memorize',
                                        arguments: {
                                          'surah':     widget.surahNumber,
                                          'ayahStart': _currentAyah,
                                          'ayahEnd':   _currentAyah,
                                        },
                                      );
                                    },
                                    icon: const Icon(
                                        Icons.psychology_rounded,
                                        color: Colors.white,
                                        size: 18),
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

  Widget _buildTajweedLegend(Color tc) {
    final rules = [
      (TajweedColors.ghunna,   'غنة'),
      (TajweedColors.ikhfa,    'إخفاء'),
      (TajweedColors.idgham,   'إدغام'),
      (TajweedColors.iqlab,    'إقلاب'),
      (TajweedColors.qalqalah, 'قلقلة'),
      (TajweedColors.madd,     'مد'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.palette_rounded,
                color: MushafColors.headerGreen, size: 18),
            const SizedBox(width: 8),
            Text(
              'أحكام التجويد',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: MushafColors.headerGreen,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: rules.map((r) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: r.$1.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: r.$1.withOpacity(0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10, height: 10,
                  decoration: BoxDecoration(
                    color: r.$1,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  r.$2,
                  style: TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 14,
                    color: r.$1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          )).toList(),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// SURAH PICKER SHEET
// ═══════════════════════════════════════════════════════════════════
class _SurahPickerSheet extends StatefulWidget {
  final ScrollController scrollController;
  final bool nightMode;
  final void Function(int surah, int page) onSurahPicked;

  const _SurahPickerSheet({
    required this.scrollController,
    required this.nightMode,
    required this.onSurahPicked,
  });

  @override
  State<_SurahPickerSheet> createState() => _SurahPickerSheetState();
}

class _SurahPickerSheetState extends State<_SurahPickerSheet> {
  List<SurahInfo> _surahs = [];
  List<SurahInfo> _filtered = [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSurahs();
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

  void _filter(String q) {
    setState(() {
      _query = q;
      _filtered = q.isEmpty
          ? _surahs
          : _surahs.where((s) =>
              s.name.contains(q) ||
              s.nameEn.toLowerCase().contains(q.toLowerCase()) ||
              s.number.toString() == q).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.nightMode ? const Color(0xFF2A1F10) : MushafColors.pageBackground;
    final tc = widget.nightMode ? MushafColors.darkText    : MushafColors.textPrimary;

    return Container(
      color: bg,
      child: Column(
        children: [
          // Handle
          const SizedBox(height: 12),
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: MushafColors.borderGold.withOpacity(0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),

          // Title
          Text(
            'قائمة السور',
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: MushafColors.headerGreen,
            ),
          ),
          const SizedBox(height: 12),

          // Search
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(
                hintText: 'ابحث عن سورة...',
                hintTextDirection: TextDirection.rtl,
                filled: true,
                fillColor: widget.nightMode
                    ? const Color(0xFF3A2D18)
                    : Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                prefixIcon: const Icon(Icons.search, color: MushafColors.headerGreen),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              style: TextStyle(fontFamily: 'Cairo', color: tc),
              onChanged: _filter,
            ),
          ),
          const SizedBox(height: 8),

          if (_loading)
            const Expanded(child: Center(
                child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen))))
          else
            Expanded(
              child: ListView.builder(
                controller: widget.scrollController,
                itemCount: _filtered.length,
                itemBuilder: (_, i) {
                  final s = _filtered[i];
                  return InkWell(
                    onTap: () => widget.onSurahPicked(s.number, s.page),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          // Number badge
                          Container(
                            width: 36, height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: MushafColors.borderGold),
                              color: widget.nightMode
                                  ? const Color(0xFF3A2D18)
                                  : MushafColors.accentGoldBg,
                            ),
                            child: Center(
                              child: Text(
                                '${s.number}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: MushafColors.borderGold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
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
                                    color: tc,
                                  ),
                                ),
                                Text(
                                  '${s.ayahCount} آية • ${s.revelationType == "meccan" ? "مكية" : "مدنية"}',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 10,
                                    color: tc.withOpacity(0.6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'ص ${s.page}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: MushafColors.headerGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
