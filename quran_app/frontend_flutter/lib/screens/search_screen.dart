// ═══════════════════════════════════════════════════════════════════
// SEARCH SCREEN — البحث في القرآن الكريم
// ═══════════════════════════════════════════════════════════════════
// Features:
//  • Full-text Arabic Quran search
//  • Instant results with highlighted matches
//  • Surah/Ayah filter
//  • Recent searches
//  • Tap result → open in Mushaf reader or recitation
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import 'mushaf_reader_screen.dart';
import 'recitation_screen.dart';

// ─────────────────────────────────────────────────────────────────────
// SEARCH RESULT MODEL
// ─────────────────────────────────────────────────────────────────────
class SearchResult {
  final int    surahNumber;
  final String surahName;
  final int    ayahNumber;
  final String text;
  final int    page;

  const SearchResult({
    required this.surahNumber,
    required this.surahName,
    required this.ayahNumber,
    required this.text,
    required this.page,
  });
}

// ─────────────────────────────────────────────────────────────────────
// SCREEN
// ─────────────────────────────────────────────────────────────────────
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl         = TextEditingController();
  final _focusNode    = FocusNode();
  Timer? _debounce;

  List<SearchResult>  _results     = [];
  List<String>        _recentSearches = [];
  bool                _loading     = false;
  String              _error       = '';
  String              _lastQuery   = '';

  @override
  void initState() {
    super.initState();
    _loadRecents();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadRecents() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _recentSearches = p.getStringList('recent_searches') ?? [];
    });
  }

  Future<void> _saveRecent(String q) async {
    if (q.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final list = [q, ..._recentSearches.where((s) => s != q)].take(8).toList();
    await p.setStringList('recent_searches', list);
    setState(() => _recentSearches = list);
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _results  = [];
        _loading  = false;
        _error    = '';
        _lastQuery = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _search(q.trim());
    });
  }

  Future<void> _search(String q) async {
    if (q == _lastQuery) return;
    _lastQuery = q;
    setState(() { _loading = true; _error = ''; });

    try {
      final raw = await apiV2.searchQuran(q);
      if (!mounted) return;
      final results = raw.map((r) => SearchResult(
        surahNumber: r['surah_number'] as int? ?? 0,
        surahName:   r['surah_name']   as String? ?? '',
        ayahNumber:  r['ayah_number']  as int? ?? 0,
        text:        r['text']         as String? ?? r['ayah_text'] as String? ?? '',
        page:        r['page']         as int? ?? 1,
      )).toList();

      setState(() {
        _results = results;
        _loading = false;
      });
      _saveRecent(q);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error   = 'حدث خطأ أثناء البحث';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      appBar: AppBar(
        backgroundColor:  MushafColors.headerGreenDark,
        foregroundColor:  Colors.white,
        titleSpacing: 0,
        title: TextField(
          controller:    _ctrl,
          focusNode:     _focusNode,
          textDirection: TextDirection.rtl,
          style: const TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 20,
            color: Colors.white,
          ),
          cursorColor: MushafColors.ornamentGold,
          decoration: const InputDecoration(
            hintText: 'ابحث في القرآن الكريم...',
            hintTextDirection: TextDirection.rtl,
            hintStyle: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: Colors.white54,
            ),
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onChanged: _onQueryChanged,
          onSubmitted: (q) {
            if (q.trim().isNotEmpty) _search(q.trim());
          },
        ),
        actions: [
          if (_ctrl.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_rounded),
              onPressed: () {
                _ctrl.clear();
                _onQueryChanged('');
                _focusNode.requestFocus();
              },
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    // Loading
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
        ),
      );
    }

    // Error
    if (_error.isNotEmpty) {
      return _buildMessage(
        icon: Icons.error_outline_rounded,
        text: _error,
        color: MushafColors.wordWrong,
      );
    }

    // No query yet — show recents
    if (_ctrl.text.trim().isEmpty) {
      return _buildRecentSearches();
    }

    // Empty results
    if (_results.isEmpty && _lastQuery.isNotEmpty) {
      return _buildMessage(
        icon: Icons.search_off_rounded,
        text: 'لم يُعثر على نتائج لـ "${_ctrl.text}"',
        color: MushafColors.textLight,
      );
    }

    // Results list
    return Column(
      children: [
        // Count
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: MushafColors.accentGoldBg,
          child: Text(
            '${_results.length} نتيجة لـ "${_ctrl.text}"',
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              color: MushafColors.textLight,
            ),
          ),
        ),
        // Results
        Expanded(
          child: ListView.separated(
            itemCount: _results.length,
            separatorBuilder: (_, __) => Divider(
              color: MushafColors.pageShadow,
              indent: 16,
              endIndent: 16,
            ),
            itemBuilder: (_, i) => _buildResultTile(_results[i]),
          ),
        ),
      ],
    );
  }

  Widget _buildRecentSearches() {
    if (_recentSearches.isEmpty) {
      return _buildMessage(
        icon: Icons.search_rounded,
        text: 'ابحث عن كلمة أو آية في القرآن الكريم',
        color: MushafColors.textLight,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () async {
                  final p = await SharedPreferences.getInstance();
                  await p.remove('recent_searches');
                  setState(() => _recentSearches = []);
                },
                child: const Text(
                  'مسح الكل',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12,
                      color: MushafColors.wordWrong),
                ),
              ),
              const Text(
                'عمليات البحث الأخيرة',
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: MushafColors.headerGreen,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _recentSearches.length,
            itemBuilder: (_, i) {
              final q = _recentSearches[i];
              return ListTile(
                leading: const Icon(Icons.history_rounded,
                    color: MushafColors.textLight),
                title: Text(
                  q,
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 18,
                    color: MushafColors.textPrimary,
                  ),
                ),
                trailing: const Icon(Icons.north_west_rounded,
                    size: 14, color: MushafColors.textLight),
                onTap: () {
                  _ctrl.text = q;
                  _ctrl.selection = TextSelection.fromPosition(
                      TextPosition(offset: q.length));
                  _search(q);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildResultTile(SearchResult result) {
    // Highlight query in text
    final highlighted = _buildHighlightedText(
      result.text,
      _ctrl.text.trim(),
    );

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => MushafReaderScreen(
            initialSurah: result.surahNumber,
            initialAyah:  result.ayahNumber,
            initialPage:  result.page,
          ),
        ));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Surah + Ayah info row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Recite button
                GestureDetector(
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => RecitationScreen(
                      surahNumber: result.surahNumber,
                      ayahNumber:  result.ayahNumber,
                    ),
                  )),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: MushafColors.headerGreen.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: MushafColors.headerGreen.withOpacity(0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.mic_rounded,
                            size: 12, color: MushafColors.headerGreen),
                        SizedBox(width: 4),
                        Text('تلاوة',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: MushafColors.headerGreen,
                            )),
                      ],
                    ),
                  ),
                ),

                // Surah name + ayah
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'آية ${result.ayahNumber}',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: MushafColors.textLight,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: MushafColors.headerGreen.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        result.surahName,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'Scheherazade',
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: MushafColors.headerGreen,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Ayah text
            Directionality(
              textDirection: TextDirection.rtl,
              child: highlighted,
            ),
          ],
        ),
      ),
    );
  }

  /// Build rich text with the matched query bolded/colored
  Widget _buildHighlightedText(String text, String query) {
    if (query.isEmpty) {
      return Text(
        text,
        textAlign: TextAlign.right,
        style: const TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: 20,
          height: 1.9,
          color: MushafColors.textPrimary,
        ),
      );
    }

    final spans = <TextSpan>[];
    int start = 0;
    final lower = text;
    final idx = lower.indexOf(query);

    if (idx == -1) {
      spans.add(TextSpan(text: text));
    } else {
      if (idx > 0) spans.add(TextSpan(text: text.substring(0, idx)));
      spans.add(TextSpan(
        text: text.substring(idx, idx + query.length),
        style: const TextStyle(
          color: MushafColors.headerGreen,
          fontWeight: FontWeight.bold,
          backgroundColor: Color(0xFFE8F5E9),
        ),
      ));
      if (idx + query.length < text.length) {
        spans.add(TextSpan(text: text.substring(idx + query.length)));
      }
    }

    return RichText(
      textAlign: TextAlign.right,
      text: TextSpan(
        style: const TextStyle(
          fontFamily: 'Scheherazade',
          fontSize: 20,
          height: 1.9,
          color: MushafColors.textPrimary,
        ),
        children: spans,
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String text,
    required Color color,
  }) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64, color: color.withOpacity(0.4)),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 20,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
