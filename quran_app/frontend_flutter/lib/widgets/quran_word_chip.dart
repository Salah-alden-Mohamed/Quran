// =================================================================
// QURAN WORD CHIP — Live status coloring widget
// =================================================================
import 'package:flutter/material.dart';

/// A single Quran word displayed with color coding based on status.
class QuranWordChip extends StatelessWidget {
  final String word;
  final String status;     // correct | almost_correct | wrong | missing | pending
  final bool isCurrent;
  final double similarity;
  final int position;

  const QuranWordChip({
    super.key,
    required this.word,
    required this.status,
    this.isCurrent  = false,
    this.similarity = 0,
    required this.position,
  });

  // ── color scheme ─────────────────────────────────────────────────
  Color get _bgColor {
    if (isCurrent) return const Color(0xFFE3F2FD);
    switch (status) {
      case 'correct':       return const Color(0xFFE8F5E9);
      case 'almost_correct':return const Color(0xFFFFF8E1);
      case 'wrong':         return const Color(0xFFFFEBEE);
      case 'missing':       return const Color(0xFFF5F5F5);
      default:              return Colors.white;
    }
  }

  Color get _borderColor {
    if (isCurrent) return const Color(0xFF1565C0);
    switch (status) {
      case 'correct':       return const Color(0xFF2E7D32);
      case 'almost_correct':return const Color(0xFFF57F17);
      case 'wrong':         return const Color(0xFFC62828);
      case 'missing':       return Colors.grey[400]!;
      default:              return Colors.grey[300]!;
    }
  }

  Color get _textColor {
    switch (status) {
      case 'correct':       return const Color(0xFF1B5E20);
      case 'almost_correct':return const Color(0xFF6D4C00);
      case 'wrong':         return const Color(0xFFB71C1C);
      case 'missing':       return Colors.grey[600]!;
      default:              return const Color(0xFF1A237E);
    }
  }

  String get _statusIcon {
    switch (status) {
      case 'correct':       return '✅';
      case 'almost_correct':return '🟡';
      case 'wrong':         return '❌';
      case 'missing':       return '⬜';
      default:              return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: _bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _borderColor,
          width: isCurrent ? 2.5 : 1.5,
        ),
        boxShadow: isCurrent
            ? [BoxShadow(
                color: const Color(0xFF1565C0).withOpacity(0.3),
                blurRadius: 8, spreadRadius: 1)]
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Word text
          Text(
            word,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: isCurrent ? 26 : 22,
              color: _textColor,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
            ),
          ),

          // Status indicator
          if (status != 'pending')
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _statusIcon,
                style: const TextStyle(fontSize: 10),
              ),
            ),

          // Similarity bar (for non-correct)
          if (status == 'almost_correct' || status == 'wrong')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SizedBox(
                width: 40,
                height: 3,
                child: LinearProgressIndicator(
                  value: similarity.clamp(0.0, 1.0),
                  backgroundColor: Colors.grey[300],
                  valueColor: AlwaysStoppedAnimation(
                    similarity >= 0.65 ? Colors.amber : Colors.red,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
