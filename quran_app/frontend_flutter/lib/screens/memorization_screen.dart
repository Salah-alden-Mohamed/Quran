// ═══════════════════════════════════════════════════════════════════
// MEMORIZATION SCREEN — Step-by-step word memorization
// ═══════════════════════════════════════════════════════════════════
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import '../widgets/mushaf_page_widget.dart';
import '../widgets/waveform_widget.dart';
import 'recitation_screen.dart';

class MemorizationScreen extends StatefulWidget {
  final int surahNumber;
  final int ayahStart;
  final int ayahEnd;

  const MemorizationScreen({
    super.key,
    this.surahNumber = 1,
    this.ayahStart   = 1,
    this.ayahEnd     = 7,
  });

  @override
  State<MemorizationScreen> createState() => _MemorizationScreenState();
}

class _MemorizationScreenState extends State<MemorizationScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _flipCtrl;
  late Animation<double>   _flipAnim;

  int    _currentAyah   = 1;
  int    _revealCount   = 0;   // how many words are shown
  bool   _showFull      = false;
  bool   _showAnswer    = false;
  AyahData? _ayahData;
  bool   _loading       = true;
  String _surahName     = '';

  @override
  void initState() {
    super.initState();
    _currentAyah = widget.ayahStart;
    _flipCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 500));
    _flipAnim = CurvedAnimation(parent: _flipCtrl, curve: Curves.easeInOut);
    _loadAyah();
  }

  @override
  void dispose() {
    _flipCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAyah() async {
    setState(() => _loading = true);
    try {
      final d = await apiV2.getAyah(widget.surahNumber, _currentAyah);
      final name = await apiV2.getSurahNameOnly(widget.surahNumber);
      if (mounted) setState(() {
        _ayahData   = d;
        _surahName  = name;
        _revealCount = 0;
        _showFull    = false;
        _showAnswer  = false;
        _loading     = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _revealNextWord() {
    if (_ayahData == null) return;
    HapticFeedback.selectionClick();
    if (_revealCount < _ayahData!.words.length) {
      setState(() => _revealCount++);
    } else {
      setState(() => _showFull = true);
    }
  }

  void _nextAyah() {
    if (_currentAyah < widget.ayahEnd) {
      setState(() => _currentAyah++);
      _loadAyah();
    } else {
      // Done — show completion
      _showCompletionDialog();
    }
  }

  void _showCompletionDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('أحسنت! 🌟',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Scheherazade', fontSize: 26)),
        content: Text(
          'لقد أكملت حفظ سورة $_surahName من الآية ${widget.ayahStart} إلى ${widget.ayahEnd}',
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
          style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: MushafColors.headerGreen),
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            child: const Text('رائع', style: TextStyle(color: Colors.white, fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      appBar: AppBar(
        backgroundColor: MushafColors.headerGreenDark,
        foregroundColor: Colors.white,
        title: Text('الحفظ — $_surahName',
            style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 18)),
        actions: [
          // Jump to recitation
          IconButton(
            icon: const Icon(Icons.mic_rounded),
            tooltip: 'تلاوة هذه الآية',
            onPressed: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => RecitationScreen(
                  surahNumber: widget.surahNumber, ayahNumber: _currentAyah),
            )),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen)))
          : _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_ayahData == null) return const Center(child: Text('خطأ في التحميل'));
    final words = _ayahData!.words;

    return Column(
      children: [
        // Progress bar
        _buildProgressBar(),

        // Main card
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Ayah number
                _buildAyahHeader(),
                const SizedBox(height: 16),

                // Mushaf-style word reveal
                _buildWordReveal(words),
                const SizedBox(height: 20),

                // Controls
                _buildMemorizationControls(words),
                const SizedBox(height: 16),

                // Tips
                _buildTipsCard(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProgressBar() {
    final progress = (_currentAyah - widget.ayahStart) /
        (widget.ayahEnd - widget.ayahStart + 1);
    return Container(
      color: MushafColors.headerGreen.withOpacity(0.08),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'الآية $_currentAyah من ${widget.ayahEnd}',
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 11,
                    color: MushafColors.textLight),
              ),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 11,
                    color: MushafColors.headerGreen, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: MushafColors.pageShadow,
              valueColor: const AlwaysStoppedAnimation(MushafColors.headerGreen),
              minHeight: 5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAyahHeader() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MushafColors.headerGreen.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MushafColors.borderGold.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 36, height: 36,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: MushafColors.headerGreen,
            ),
            child: Center(child: Text(
              _toArabicNum(_currentAyah),
              style: const TextStyle(
                  fontFamily: 'Scheherazade', fontSize: 14, color: Colors.white),
            )),
          ),
          const SizedBox(width: 12),
          Text(
            'آية $_currentAyah  •  $_surahName',
            style: const TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 18,
              color: MushafColors.headerGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWordReveal(List<String> words) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: MushafColors.pageBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafColors.borderGold.withOpacity(0.4)),
        boxShadow: [
          BoxShadow(
            color: MushafColors.pageShadow.withOpacity(0.5),
            blurRadius: 8,
          ),
        ],
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Wrap(
          spacing: 8,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: words.asMap().entries.map((e) {
            final idx     = e.key;
            final word    = e.value;
            final reveal  = _showFull || idx < _revealCount;
            final isNext  = idx == _revealCount && !_showFull;

            return AnimatedOpacity(
              opacity: reveal ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 400),
              child: reveal
                  ? Text(
                      word,
                      style: TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 26,
                        height: 2.0,
                        color: idx < _revealCount - 1
                            ? MushafColors.textPrimary
                            : MushafColors.headerGreen,
                        fontWeight: idx == _revealCount - 1
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    )
                  : Container(
                      width: 60,
                      height: 36,
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isNext
                            ? MushafColors.borderGold.withOpacity(0.2)
                            : MushafColors.pageShadow,
                        borderRadius: BorderRadius.circular(6),
                        border: isNext
                            ? Border.all(color: MushafColors.borderGold, width: 1.5)
                            : null,
                      ),
                    ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildMemorizationControls(List<String> words) {
    final allRevealed = _showFull || _revealCount >= words.length;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // Reveal next word
            if (!allRevealed)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: MushafColors.headerGreen,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                onPressed: _revealNextWord,
                icon: const Icon(Icons.visibility_rounded, color: Colors.white, size: 18),
                label: Text(
                  _revealCount == 0 ? 'ابدأ الكشف' : 'الكلمة التالية',
                  style: const TextStyle(fontFamily: 'Cairo', color: Colors.white),
                ),
              ),

            // Show all
            if (!_showFull)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: MushafColors.headerGreen,
                  side: const BorderSide(color: MushafColors.headerGreen),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                onPressed: () => setState(() => _showFull = true),
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                label: const Text('إظهار الكل', style: TextStyle(fontFamily: 'Cairo')),
              ),
          ],
        ),
        if (allRevealed) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: MushafColors.wordWrong,
                    side: const BorderSide(color: MushafColors.wordWrong),
                  ),
                  onPressed: _loadAyah,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('أعد المحاولة', style: TextStyle(fontFamily: 'Cairo')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: MushafColors.wordCorrect,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _nextAyah,
                  icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 16),
                  label: const Text('حفظت ✓', style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTipsCard() {
    final tips = [
      '📖 اقرأ الآية بتمعن قبل البدء',
      '🔊 قل الكلمة بصوت عالٍ عند كشفها',
      '🔄 كرر المحاولة حتى تحفظ دون خطأ',
      '⏰ خصص 15 دقيقة يومياً للحفظ',
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MushafColors.accentGoldBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MushafColors.borderGold.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Text('نصائح الحفظ',
              style: TextStyle(fontFamily: 'Scheherazade', fontSize: 16,
                  color: MushafColors.headerGreen, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...tips.map((t) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(t, textDirection: TextDirection.rtl,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 12,
                    color: MushafColors.textSecondary)),
          )),
        ],
      ),
    );
  }

  String _toArabicNum(int n) {
    const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c); return d != null ? ar[d] : c;
    }).join();
  }
}
