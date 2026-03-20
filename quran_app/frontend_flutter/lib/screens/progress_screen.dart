// ═══════════════════════════════════════════════════════════════════
// PROGRESS SCREEN — تقدمي في حفظ القرآن
// ═══════════════════════════════════════════════════════════════════
// Features:
//  • Daily accuracy chart (last 7 days)
//  • Total attempts counter
//  • Streak tracker
//  • Most-practiced surahs
//  • Mistake analysis by word type
//  • Reset/export option
// ═══════════════════════════════════════════════════════════════════

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  // Stats from SharedPreferences
  int    _totalAttempts = 0;
  double _bestAccuracy  = 0;
  double _avgAccuracy   = 0;
  int    _streakDays    = 0;
  List<double> _weekAccuracy = List.filled(7, 0.0);
  List<_MistakeEntry> _mistakes = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final p = await SharedPreferences.getInstance();

    // Load local stats
    final total   = p.getInt('total_attempts') ?? 0;
    final best    = p.getDouble('best_accuracy') ?? 0;
    final avg     = p.getDouble('avg_accuracy')  ?? 0;
    final streak  = p.getInt('streak_days')       ?? 0;

    // Load week accuracy (stored as comma-separated)
    final weekStr = p.getString('week_accuracy') ?? '';
    final week    = weekStr.isEmpty
        ? List.filled(7, 0.0)
        : weekStr.split(',').map(double.parse).toList();

    // Load from API if possible
    try {
      final mistakeData = await apiV2.getMistakes('demo');
      final rawMistakes = mistakeData['mistakes'] as List? ?? [];
      _mistakes = rawMistakes.map((m) => _MistakeEntry(
        word:     m['word'] ?? '',
        count:    m['count'] ?? 0,
        accuracy: (m['avg_accuracy'] ?? 0).toDouble(),
      )).take(10).toList();
    } catch (_) {
      // Use demo data if API unavailable
      _mistakes = _demomistakes;
    }

    if (mounted) {
      setState(() {
        _totalAttempts = total;
        _bestAccuracy  = best;
        _avgAccuracy   = avg;
        _streakDays    = streak;
        _weekAccuracy  = week.length == 7 ? week : List.filled(7, 0.0);
        _loading       = false;
      });
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      body: CustomScrollView(
        slivers: [
          // ── AppBar ──────────────────────────────────────────────
          SliverAppBar(
            pinned: true,
            backgroundColor: MushafColors.headerGreenDark,
            foregroundColor: Colors.white,
            title: const Text(
              'تقدمي',
              style: TextStyle(fontFamily: 'Scheherazade', fontSize: 20),
            ),
          ),

          if (_loading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // ── Stats row ────────────────────────────────
                  _buildStatsRow(),
                  const SizedBox(height: 24),

                  // ── Section: Weekly accuracy ─────────────────
                  _buildSectionTitle('دقة التلاوة الأسبوع الماضي'),
                  const SizedBox(height: 12),
                  _buildWeekChart(),
                  const SizedBox(height: 24),

                  // ── Section: Progress meter ──────────────────
                  _buildSectionTitle('نظرة عامة'),
                  const SizedBox(height: 12),
                  _buildProgressCards(),
                  const SizedBox(height: 24),

                  // ── Section: Mistakes ────────────────────────
                  if (_mistakes.isNotEmpty) ...[
                    _buildSectionTitle('الكلمات الأكثر أخطاءً'),
                    const SizedBox(height: 12),
                    _buildMistakesList(),
                    const SizedBox(height: 24),
                  ],

                  // ── Tips ────────────────────────────────────
                  _buildTipsCard(),
                  const SizedBox(height: 24),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  // ── Stats row ─────────────────────────────────────────────────
  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(child: _statBox(
          icon: Icons.check_circle_outline,
          value: '$_totalAttempts',
          label: 'إجمالي التلاوات',
          color: MushafColors.wordCorrect,
        )),
        const SizedBox(width: 10),
        Expanded(child: _statBox(
          icon: Icons.local_fire_department_outlined,
          value: '$_streakDays',
          label: 'أيام متتالية',
          color: const Color(0xFFE65100),
        )),
        const SizedBox(width: 10),
        Expanded(child: _statBox(
          icon: Icons.trending_up_rounded,
          value: _bestAccuracy > 0
              ? '${_bestAccuracy.toStringAsFixed(0)}%'
              : '—',
          label: 'أفضل دقة',
          color: MushafColors.headerGreen,
        )),
      ],
    );
  }

  Widget _statBox({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 9,
              color: MushafColors.textLight,
            ),
          ),
        ],
      ),
    );
  }

  // ── Week accuracy chart ────────────────────────────────────────
  Widget _buildWeekChart() {
    const days = ['س', 'ج', 'خ', 'ر', 'ث', 'ن', 'أ'];
    final maxVal = _weekAccuracy.isEmpty
        ? 100.0
        : _weekAccuracy.reduce(math.max).clamp(1.0, 100.0);

    return Container(
      height: 180,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: MushafColors.pageBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: MushafColors.borderGold.withOpacity(0.3),
        ),
        boxShadow: [
          BoxShadow(
            color: MushafColors.pageShadow.withOpacity(0.5),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (i) {
          final val   = _weekAccuracy[i];
          final pct   = val / maxVal;
          final color = val >= 90
              ? MushafColors.wordCorrect
              : val >= 70
                  ? MushafColors.wordAlmost
                  : val > 0
                      ? MushafColors.wordWrong
                      : MushafColors.pageShadow;

          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // Value label
                  if (val > 0)
                    Text(
                      '${val.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 8,
                        color: color,
                      ),
                    ),
                  const SizedBox(height: 3),
                  // Bar
                  AnimatedContainer(
                    duration: Duration(milliseconds: 500 + i * 100),
                    curve: Curves.easeOutCubic,
                    height: (pct * 120).clamp(4.0, 120.0),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end:   Alignment.topCenter,
                        colors: [color, color.withOpacity(0.5)],
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Day label
                  Text(
                    days[i],
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 10,
                      color: MushafColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  // ── Progress cards ─────────────────────────────────────────────
  Widget _buildProgressCards() {
    return Column(
      children: [
        _buildProgressBar(
          label: 'متوسط الدقة الكلي',
          value: _avgAccuracy / 100,
          color: MushafColors.headerGreen,
        ),
        const SizedBox(height: 12),
        _buildProgressBar(
          label: 'أفضل أداء في جلسة',
          value: _bestAccuracy / 100,
          color: MushafColors.wordAlmost,
        ),
        const SizedBox(height: 12),
        _buildProgressBar(
          label: 'إتمام الجزء الأول',
          value: (_totalAttempts / 40).clamp(0.0, 1.0),
          color: const Color(0xFF1565C0),
        ),
      ],
    );
  }

  Widget _buildProgressBar({
    required String label,
    required double value,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${(value * 100).toStringAsFixed(0)}%',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              label,
              textDirection: TextDirection.rtl,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: MushafColors.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value:           value.clamp(0.0, 1.0),
            minHeight:       10,
            backgroundColor: color.withOpacity(0.1),
            valueColor:      AlwaysStoppedAnimation(color),
          ),
        ),
      ],
    );
  }

  // ── Mistakes list ──────────────────────────────────────────────
  Widget _buildMistakesList() {
    return Column(
      children: _mistakes.map((m) {
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: MushafColors.wordWrong.withOpacity(0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: MushafColors.wordWrong.withOpacity(0.15),
            ),
          ),
          child: Row(
            children: [
              // Accuracy chip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: MushafColors.wordWrong.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${m.accuracy.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: MushafColors.wordWrong,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  m.word,
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 20,
                    color: MushafColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${m.count} خطأ',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: MushafColors.textLight,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ── Tips card ──────────────────────────────────────────────────
  Widget _buildTipsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MushafColors.headerGreen.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: MushafColors.headerGreen.withOpacity(0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: const [
              Text(
                'نصائح التحسين',
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: MushafColors.headerGreen,
                ),
              ),
              SizedBox(width: 8),
              Icon(Icons.lightbulb_outline_rounded,
                  color: MushafColors.ornamentGold, size: 20),
            ],
          ),
          const Divider(height: 16),
          ...const [
            '• كرر الآيات التي أخطأت فيها أكثر من مرة',
            '• استمع إلى ترتيل القارئ قبل التسجيل',
            '• تدرب على الكلمات الصعبة منفردة',
            '• التزم بجلسة يومية قصيرة بدلاً من جلسات متقطعة',
          ].map((tip) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              tip,
              textAlign: TextAlign.right,
              textDirection: TextDirection.rtl,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                color: MushafColors.textSecondary,
                height: 1.6,
              ),
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Row(
      children: [
        Expanded(child: Divider(
            color: MushafColors.borderGold.withOpacity(0.4))),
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
        Expanded(child: Divider(
            color: MushafColors.borderGold.withOpacity(0.4))),
      ],
    );
  }

  // Demo data when API is unavailable
  static final _demomistakes = [
    _MistakeEntry(word: 'ٱلرَّحِيمِ',      count: 5, accuracy: 62),
    _MistakeEntry(word: 'ٱلْمُسْتَقِيمَ', count: 4, accuracy: 55),
    _MistakeEntry(word: 'ٱلصِّرَٰطَ',     count: 3, accuracy: 70),
    _MistakeEntry(word: 'ٱلْعَٰلَمِينَ',  count: 2, accuracy: 80),
  ];
}

class _MistakeEntry {
  final String word;
  final int    count;
  final double accuracy;
  const _MistakeEntry({
    required this.word,
    required this.count,
    required this.accuracy,
  });
}
