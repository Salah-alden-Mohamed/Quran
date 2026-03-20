// =================================================================
// RESULT OVERLAY  — Full comparison result summary
// =================================================================
import 'package:flutter/material.dart';
import '../models/recitation_result_v2.dart';

class ResultOverlay extends StatelessWidget {
  final RecitationResultV2 result;
  final VoidCallback onClose;
  final VoidCallback onNextAyah;
  final VoidCallback onRetry;

  const ResultOverlay({
    super.key,
    required this.result,
    required this.onClose,
    required this.onNextAyah,
    required this.onRetry,
  });

  Color get _gradeColor {
    final s = result.accuracyScore;
    if (s >= 95) return const Color(0xFF1B5E20);
    if (s >= 85) return const Color(0xFF2E7D32);
    if (s >= 70) return const Color(0xFFF57F17);
    if (s >= 50) return const Color(0xFFE65100);
    return const Color(0xFFB71C1C);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onClose,
      child: Container(
        color: Colors.black54,
        child: Center(
          child: GestureDetector(
            onTap: () {}, // prevent close when tapping card
            child: Card(
              margin: const EdgeInsets.all(20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Title
                    Text('نتيجة التلاوة',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    const Divider(height: 24),

                    // Score circle
                    _buildScoreCircle(),
                    const SizedBox(height: 16),

                    // Grade label
                    Text(result.grade,
                        style: TextStyle(
                            color: _gradeColor,
                            fontSize: 24,
                            fontFamily: 'Scheherazade',
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),

                    // Feedback
                    Text(result.feedbackMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontFamily: 'Scheherazade', fontSize: 16)),
                    const SizedBox(height: 16),

                    // Word stats
                    _buildStatRow(result),
                    const SizedBox(height: 12),

                    // Word list
                    if (result.words.isNotEmpty)
                      _buildWordBreakdown(),
                    const SizedBox(height: 16),

                    // Buttons
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _overlayBtn(
                          icon: Icons.replay,
                          label: 'أعد المحاولة',
                          color: Colors.orange,
                          onTap: onRetry,
                        ),
                        _overlayBtn(
                          icon: Icons.arrow_forward,
                          label: 'الآية التالية',
                          color: const Color(0xFF1A5C3A),
                          onTap: onNextAyah,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScoreCircle() {
    return SizedBox(
      width: 110,
      height: 110,
      child: Stack(alignment: Alignment.center, children: [
        CircularProgressIndicator(
          value: result.accuracyScore / 100,
          strokeWidth: 10,
          backgroundColor: Colors.grey[200],
          valueColor: AlwaysStoppedAnimation(_gradeColor),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${result.accuracyScore.toStringAsFixed(0)}%',
                style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: _gradeColor)),
          ],
        ),
      ]),
    );
  }

  Widget _buildStatRow(RecitationResultV2 r) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _statChip('✅', r.correctCount.toString(), Colors.green),
        _statChip('🟡', r.almostCount.toString(), Colors.amber[700]!),
        _statChip('❌', r.wrongCount.toString(), Colors.red),
        _statChip('⬜', r.missingCount.toString(), Colors.grey),
      ],
    );
  }

  Widget _statChip(String icon, String val, Color color) {
    return Column(children: [
      Text(icon, style: const TextStyle(fontSize: 20)),
      Text(val, style: TextStyle(
          fontWeight: FontWeight.bold, color: color, fontSize: 16)),
    ]);
  }

  Widget _buildWordBreakdown() {
    final nonCorrect = result.words.where((w) => !w.isCorrect).toList();
    if (nonCorrect.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(maxHeight: 120),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: nonCorrect.length,
        itemBuilder: (_, i) {
          final w = nonCorrect[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(w.isAlmostCorrect ? '🟡' : w.isWrong ? '❌' : '⬜'),
                const SizedBox(width: 8),
                Text(w.correctWord,
                    style: const TextStyle(
                        fontFamily: 'Scheherazade', fontSize: 16)),
                if (w.saidWord != null && w.saidWord!.isNotEmpty) ...[
                  const Text(' ← ', style: TextStyle(color: Colors.grey)),
                  Text(w.saidWord!,
                      style: const TextStyle(
                          fontFamily: 'Scheherazade',
                          fontSize: 14, color: Colors.red)),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _overlayBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontFamily: 'Scheherazade')),
    );
  }
}
