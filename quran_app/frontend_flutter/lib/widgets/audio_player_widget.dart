// ═══════════════════════════════════════════════════════════════════
// QURAN AUDIO PLAYER WIDGET — Bottom sheet player
// ═══════════════════════════════════════════════════════════════════
// A persistent mini-player that docks at the bottom of any screen.
// Shows: reciter name, surah/ayah, progress bar, controls.
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../services/quran_audio_service.dart';

// ─────────────────────────────────────────────────────────────────────
// MINI PLAYER (persistent bottom bar)
// ─────────────────────────────────────────────────────────────────────
class QuranMiniPlayer extends StatefulWidget {
  final VoidCallback? onExpand;

  const QuranMiniPlayer({super.key, this.onExpand});

  @override
  State<QuranMiniPlayer> createState() => _QuranMiniPlayerState();
}

class _QuranMiniPlayerState extends State<QuranMiniPlayer> {
  late StreamSubscription<QuranAudioState> _sub;
  QuranAudioState _audioState = QuranAudioState(reciter: kReciters[0]);

  @override
  void initState() {
    super.initState();
    _audioState = quranAudio.state;
    _sub = quranAudio.stateStream.listen((s) {
      if (mounted) setState(() => _audioState = s);
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_audioState.state == QuranPlayerState.idle ||
        _audioState.state == QuranPlayerState.stopped) {
      return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: () {
        widget.onExpand?.call();
        _showFullPlayer(context);
      },
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          color: MushafColors.headerGreenDark,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          children: [
            // Progress
            LinearProgressIndicator(
              value: _audioState.progress.clamp(0.0, 1.0),
              backgroundColor: Colors.white12,
              valueColor: const AlwaysStoppedAnimation(MushafColors.ornamentGold),
              minHeight: 2,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    // Info
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${_audioState.reciter.nameAr}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: Colors.white60,
                            ),
                          ),
                          Text(
                            'سورة ${_audioState.surahNumber} — آية ${_audioState.ayahNumber}',
                            style: const TextStyle(
                              fontFamily: 'Scheherazade',
                              fontSize: 14,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Controls
                    if (_audioState.isLoading)
                      const SizedBox(
                        width: 32, height: 32,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                    else
                      IconButton(
                        icon: Icon(
                          _audioState.isPlaying
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_filled_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          if (_audioState.isPlaying) {
                            quranAudio.pause();
                          } else {
                            quranAudio.resume();
                          }
                        },
                      ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white54, size: 20),
                      onPressed: () {
                        quranAudio.stop();
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFullPlayer(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: MushafColors.headerGreenDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const QuranFullPlayerSheet(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// FULL PLAYER SHEET
// ─────────────────────────────────────────────────────────────────────
class QuranFullPlayerSheet extends StatefulWidget {
  const QuranFullPlayerSheet({super.key});

  @override
  State<QuranFullPlayerSheet> createState() => _QuranFullPlayerSheetState();
}

class _QuranFullPlayerSheetState extends State<QuranFullPlayerSheet> {
  late StreamSubscription<QuranAudioState> _sub;
  QuranAudioState _state = QuranAudioState(reciter: kReciters[0]);

  @override
  void initState() {
    super.initState();
    _state = quranAudio.state;
    _sub = quranAudio.stateStream.listen((s) {
      if (mounted) setState(() => _state = s);
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          const SizedBox(height: 12),
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),

          // Surah / Ayah info
          Text(
            'سورة ${_state.surahNumber}',
            style: const TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'آية ${_state.ayahNumber}',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: Colors.white60,
            ),
          ),
          const SizedBox(height: 24),

          // Progress bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              children: [
                Slider(
                  value: _state.progress.clamp(0.0, 1.0),
                  activeColor:   MushafColors.ornamentGold,
                  inactiveColor: Colors.white24,
                  onChanged: (v) {
                    final ms = (_state.duration.inMilliseconds * v).round();
                    quranAudio.seekTo(Duration(milliseconds: ms));
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatDuration(_state.duration - _state.position),
                      style: const TextStyle(
                          fontFamily: 'Cairo', fontSize: 10, color: Colors.white54),
                    ),
                    Text(
                      _formatDuration(_state.position),
                      style: const TextStyle(
                          fontFamily: 'Cairo', fontSize: 10, color: Colors.white54),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Control row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Repeat
              _ctrlBtn(
                icon: _repeatIcon(),
                color: _state.repeatMode != RepeatMode.off
                    ? MushafColors.ornamentGold
                    : Colors.white54,
                onTap: () {
                  HapticFeedback.selectionClick();
                  quranAudio.toggleRepeat();
                },
              ),

              // Previous ayah
              _ctrlBtn(
                icon: Icons.skip_next_rounded,
                size: 32,
                onTap: () {
                  HapticFeedback.lightImpact();
                  quranAudio.playAyah(
                    _state.surahNumber,
                    (_state.ayahNumber - 1).clamp(1, 9999),
                  );
                },
              ),

              // Play/Pause main
              GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  if (_state.isPlaying) {
                    quranAudio.pause();
                  } else {
                    quranAudio.resume();
                  }
                },
                child: Container(
                  width: 72, height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: MushafColors.ornamentGold,
                    boxShadow: [
                      BoxShadow(
                        color: MushafColors.ornamentGold.withOpacity(0.4),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: _state.isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : Icon(
                          _state.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 40,
                        ),
                ),
              ),

              // Next ayah
              _ctrlBtn(
                icon: Icons.skip_previous_rounded,
                size: 32,
                onTap: () {
                  HapticFeedback.lightImpact();
                  quranAudio.playAyah(
                    _state.surahNumber,
                    _state.ayahNumber + 1,
                  );
                },
              ),

              // Speed
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  final speeds = [0.75, 1.0, 1.25, 1.5];
                  final idx = speeds.indexOf(_state.speed);
                  quranAudio.setSpeed(speeds[(idx + 1) % speeds.length]);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_state.speed}x',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Reciter selection
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'اختر القارئ',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontFamily: 'Scheherazade',
                    fontSize: 16,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    itemCount: kReciters.length,
                    itemBuilder: (_, i) {
                      final r = kReciters[i];
                      final isSelected = r.id == _state.reciter.id;
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          quranAudio.setReciter(r);
                        },
                        child: Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? MushafColors.ornamentGold
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            r.nameAr,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: isSelected ? Colors.white : Colors.white70,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _ctrlBtn({
    required IconData icon,
    double? size,
    Color? color,
    required VoidCallback onTap,
  }) {
    return IconButton(
      icon: Icon(icon, color: color ?? Colors.white, size: size ?? 28),
      onPressed: onTap,
    );
  }

  IconData _repeatIcon() {
    switch (_state.repeatMode) {
      case RepeatMode.single: return Icons.repeat_one_rounded;
      case RepeatMode.surah:  return Icons.repeat_rounded;
      case RepeatMode.off:    return Icons.repeat_rounded;
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
