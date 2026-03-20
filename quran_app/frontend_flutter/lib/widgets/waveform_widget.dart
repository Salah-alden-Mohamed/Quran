// ═══════════════════════════════════════════════════════════════════
// WAVEFORM WIDGET — Real-time audio waveform visualization
// ═══════════════════════════════════════════════════════════════════
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────
// WAVEFORM WIDGET
// ─────────────────────────────────────────────────────────────────────
class WaveformWidget extends StatelessWidget {
  final List<double> data;       // normalized 0.0–1.0 amplitudes
  final bool   isActive;
  final Color  color;
  final double height;
  final double barWidth;
  final double barSpacing;

  const WaveformWidget({
    super.key,
    required this.data,
    this.isActive    = false,
    this.color       = MushafColors.headerGreen,
    this.height      = 48,
    this.barWidth    = 3.0,
    this.barSpacing  = 2.0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _WaveformPainter(
          data:       data,
          isActive:   isActive,
          color:      color,
          barWidth:   barWidth,
          barSpacing: barSpacing,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> data;
  final bool   isActive;
  final Color  color;
  final double barWidth;
  final double barSpacing;

  _WaveformPainter({
    required this.data,
    required this.isActive,
    required this.color,
    required this.barWidth,
    required this.barSpacing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final step   = barWidth + barSpacing;
    final count  = (size.width / step).floor();
    final start  = (data.length - count).clamp(0, data.length);
    final slice  = data.sublist(start);
    final cy     = size.height / 2;

    for (int i = 0; i < slice.length; i++) {
      final h       = (slice[i] * cy * 0.9).clamp(2.0, cy - 2);
      final x       = i * step;

      // Gradient from base color → lighter at top
      final opacity = isActive ? (0.4 + slice[i] * 0.6) : 0.2;
      final paint   = Paint()
        ..color       = color.withOpacity(opacity)
        ..strokeWidth = barWidth
        ..strokeCap   = StrokeCap.round
        ..style       = PaintingStyle.stroke;

      canvas.drawLine(
        Offset(x + barWidth / 2, cy - h),
        Offset(x + barWidth / 2, cy + h),
        paint,
      );
    }

    // Center line when idle
    if (!isActive) {
      canvas.drawLine(
        Offset(0, cy),
        Offset(size.width, cy),
        Paint()
          ..color     = color.withOpacity(0.15)
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.data != data || old.isActive != isActive || old.color != color;
}

// ─────────────────────────────────────────────────────────────────────
// RECORDING BUTTON — Animated mic button
// ─────────────────────────────────────────────────────────────────────
class RecordingButton extends StatefulWidget {
  final bool         isRecording;
  final VoidCallback onTap;
  final double       size;

  const RecordingButton({
    super.key,
    required this.isRecording,
    required this.onTap,
    this.size = 72,
  });

  @override
  State<RecordingButton> createState() => _RecordingButtonState();
}

class _RecordingButtonState extends State<RecordingButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _anim;
  late Animation<double>   _pulse;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulse = Tween<double>(begin: 0.9, end: 1.1).animate(
      CurvedAnimation(parent: _anim, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.size;

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, child) {
          final scale = widget.isRecording ? _pulse.value : 1.0;
          return Transform.scale(
            scale: scale,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Outer glow ring (recording only)
                if (widget.isRecording)
                  Container(
                    width:  r + 20,
                    height: r + 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: MushafColors.wordWrong.withOpacity(0.1 * _pulse.value),
                    ),
                  ),

                // Main button
                Container(
                  width:  r,
                  height: r,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: widget.isRecording
                          ? [MushafColors.wordWrong, const Color(0xFF8B0000)]
                          : [MushafColors.headerGreen, MushafColors.headerGreenDark],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (widget.isRecording
                                ? MushafColors.wordWrong
                                : MushafColors.headerGreen)
                            .withOpacity(0.4),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ],
                    border: Border.all(
                      color: MushafColors.ornamentGold.withOpacity(0.5),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    widget.isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                    color: Colors.white,
                    size: r * 0.45,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// ACCURACY RING — Circular progress showing recitation score
// ─────────────────────────────────────────────────────────────────────
class AccuracyRing extends StatefulWidget {
  final double accuracy;   // 0–100
  final double size;

  const AccuracyRing({
    super.key,
    required this.accuracy,
    this.size = 100,
  });

  @override
  State<AccuracyRing> createState() => _AccuracyRingState();
}

class _AccuracyRingState extends State<AccuracyRing>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double>   _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200));
    _anim = Tween<double>(begin: 0, end: widget.accuracy / 100)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) {
        final pct = _anim.value;
        final color = pct >= 0.9
            ? MushafColors.wordCorrect
            : pct >= 0.7
                ? MushafColors.wordAlmost
                : MushafColors.wordWrong;

        return SizedBox(
          width:  widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Ring
              SizedBox(
                width:  widget.size,
                height: widget.size,
                child: CircularProgressIndicator(
                  value:           pct,
                  strokeWidth:     8,
                  backgroundColor: color.withOpacity(0.15),
                  valueColor:      AlwaysStoppedAnimation(color),
                ),
              ),
              // Score text
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(pct * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: widget.size * 0.26,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  Text(
                    _label(pct),
                    style: TextStyle(
                      fontFamily: 'Scheherazade',
                      fontSize: widget.size * 0.14,
                      color: color.withOpacity(0.8),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  String _label(double p) {
    if (p >= 0.95) return 'ممتاز';
    if (p >= 0.85) return 'جيد جداً';
    if (p >= 0.70) return 'جيد';
    if (p >= 0.50) return 'مقبول';
    return 'راجع';
  }
}

// ─────────────────────────────────────────────────────────────────────
// FEEDBACK CARD — Arabic feedback message below Quran text
// ─────────────────────────────────────────────────────────────────────
class FeedbackCard extends StatelessWidget {
  final String message;
  final double accuracy;

  const FeedbackCard({
    super.key,
    required this.message,
    required this.accuracy,
  });

  @override
  Widget build(BuildContext context) {
    final color = accuracy >= 90
        ? MushafColors.wordCorrect
        : accuracy >= 70
            ? MushafColors.wordAlmost
            : MushafColors.wordWrong;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3), width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            accuracy >= 90
                ? Icons.check_circle_rounded
                : accuracy >= 70
                    ? Icons.info_rounded
                    : Icons.warning_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              textAlign: TextAlign.right,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: 'Scheherazade',
                fontSize: 18,
                height: 1.6,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
