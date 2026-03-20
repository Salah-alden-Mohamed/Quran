// ============================================================
// QURAN WORD WIDGET — Core UI Component
// Renders a single Quran word with correct/wrong/missing styling
// ============================================================

import 'package:flutter/material.dart';
import '../screens/recitation_screen.dart';

class QuranWordWidget extends StatefulWidget {
  final String word;
  final WordStatus status;
  final int position;
  final String? saidWord;
  final double similarity;
  final double fontSize;
  final VoidCallback? onTap;

  const QuranWordWidget({
    super.key,
    required this.word,
    required this.status,
    required this.position,
    this.saidWord,
    this.similarity = 0.0,
    this.fontSize = 28.0,
    this.onTap,
  });

  @override
  State<QuranWordWidget> createState() => _QuranWordWidgetState();
}

class _QuranWordWidgetState extends State<QuranWordWidget>
    with SingleTickerProviderStateMixin {
  
  late AnimationController _controller;
  late Animation<double> _scaleAnim;
  bool _showTooltip = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _scaleAnim = Tween<double>(begin: 0.9, end: 1.0)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
    
    // Animate in with delay based on position
    Future.delayed(Duration(milliseconds: widget.position * 50), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scaleAnim,
      child: GestureDetector(
        onTap: () {
          widget.onTap?.call();
          if (widget.status != WordStatus.neutral && widget.status != WordStatus.correct) {
            setState(() => _showTooltip = !_showTooltip);
          }
        },
        child: Tooltip(
          message: _getTooltip(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: _getBackgroundColor(),
              borderRadius: BorderRadius.circular(6),
              border: _getBorder(),
              boxShadow: _getGlow(),
            ),
            child: Text(
              widget.word,
              style: TextStyle(
                fontFamily: 'Scheherazade New',
                fontSize: widget.fontSize,
                color: _getTextColor(),
                height: 1.8,
                decoration: _getDecoration(),
                decorationColor: _getDecorationColor(),
                decorationStyle: widget.status == WordStatus.wrong
                    ? TextDecorationStyle.wavy
                    : TextDecorationStyle.dashed,
              ),
              textDirection: TextDirection.rtl,
            ),
          ),
        ),
      ),
    );
  }

  Color _getTextColor() {
    switch (widget.status) {
      case WordStatus.correct: return const Color(0xFF4ADE80);
      case WordStatus.wrong: return const Color(0xFFF87171);
      case WordStatus.missing: return const Color(0xFF6E7681);
      case WordStatus.neutral: return const Color(0xFFE6EDF3);
    }
  }

  Color? _getBackgroundColor() {
    switch (widget.status) {
      case WordStatus.correct: return const Color(0xFF4ADE80).withOpacity(0.12);
      case WordStatus.wrong: return const Color(0xFFF87171).withOpacity(0.12);
      case WordStatus.missing: return const Color(0xFF6E7681).withOpacity(0.12);
      case WordStatus.neutral: return Colors.transparent;
    }
  }

  Border? _getBorder() {
    if (widget.status == WordStatus.neutral) return null;
    return Border.all(
      color: _getTextColor().withOpacity(0.3),
      width: 1,
    );
  }

  List<BoxShadow>? _getGlow() {
    if (widget.status == WordStatus.correct) {
      return [BoxShadow(color: const Color(0xFF4ADE80).withOpacity(0.2), blurRadius: 8)];
    }
    return null;
  }

  TextDecoration? _getDecoration() {
    switch (widget.status) {
      case WordStatus.wrong: return TextDecoration.underline;
      case WordStatus.missing: return TextDecoration.underline;
      default: return null;
    }
  }

  Color? _getDecorationColor() {
    switch (widget.status) {
      case WordStatus.wrong: return const Color(0xFFF87171);
      case WordStatus.missing: return const Color(0xFF6E7681);
      default: return null;
    }
  }

  String _getTooltip() {
    if (widget.status == WordStatus.wrong && widget.saidWord != null) {
      return 'قلت: ${widget.saidWord}';
    }
    if (widget.status == WordStatus.missing) return 'كلمة محذوفة';
    return '';
  }
}
