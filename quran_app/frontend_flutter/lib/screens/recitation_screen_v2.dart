// =================================================================
// RECITATION SCREEN  v2  — Real-Time WebSocket Streaming
// =================================================================
// Features:
//   • Live word-by-word highlighting (correct/wrong/missing/almost)
//   • WebSocket audio/text streaming with <500 ms latency
//   • Live waveform visualizer
//   • Auto-scroll as words are confirmed
//   • Hint button (reveal next word)
//   • Smart Arabic feedback messages
//   • Progress indicator + accuracy score
//   • Full result summary overlay
// =================================================================

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recitation_result_v2.dart';
import '../services/ws_recitation_service.dart';
import '../widgets/quran_word_chip.dart';
import '../widgets/waveform_widget.dart';
import '../widgets/result_overlay.dart';

// ─────────────────────────────────────────────────────────────────────
// SCREEN
// ─────────────────────────────────────────────────────────────────────

class RecitationScreenV2 extends StatefulWidget {
  final int surahNumber;
  final int ayahNumber;

  const RecitationScreenV2({
    super.key,
    this.surahNumber = 1,
    this.ayahNumber  = 1,
  });

  @override
  State<RecitationScreenV2> createState() => _RecitationScreenV2State();
}

class _RecitationScreenV2State extends State<RecitationScreenV2>
    with SingleTickerProviderStateMixin {
  // ── services ────────────────────────────────────────────────────────
  final RecitationWebSocketService _ws = RecitationWebSocketService();
  final ScrollController _scrollCtrl   = ScrollController();
  final TextEditingController _textCtrl = TextEditingController();

  // ── state ───────────────────────────────────────────────────────────
  SessionState _sessionState  = SessionState.idle;
  List<WordPartial> _liveWords = [];
  int _currentPosition        = 0;
  int _totalWords             = 0;
  String _ayahText            = '';
  List<String> _ayahWordsList = [];
  String _hintWord            = '';
  String _feedbackMsg         = '';
  double _accuracy            = 0;
  RecitationResultV2? _finalResult;
  bool _isRecording           = false;
  bool _showResult            = false;
  double _avgLatencyMs        = 0;
  final List<double> _waveformData = List.filled(40, 0.0);

  // ── stream subscriptions ────────────────────────────────────────────
  StreamSubscription<RecitationUpdate>? _updateSub;
  StreamSubscription<SessionState>?     _stateSub;
  Timer? _waveTimer;

  // ── lifecycle ───────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _subscribeStreams();
    _startSession();
    _startFakeWaveform(); // replace with real mic data in production
  }

  @override
  void dispose() {
    _updateSub?.cancel();
    _stateSub?.cancel();
    _waveTimer?.cancel();
    _ws.dispose();
    _scrollCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  void _subscribeStreams() {
    _stateSub = _ws.states.listen((s) {
      if (mounted) setState(() => _sessionState = s);
    });

    _updateSub = _ws.updates.listen((update) {
      if (!mounted) return;
      switch (update.type) {
        case 'ready':
          setState(() {
            _ayahText       = _ws.ayahText;
            _ayahWordsList  = _ws.words;
            _totalWords     = _ws.totalWords;
            _liveWords      = [];
            _currentPosition = 0;
            _hintWord       = '';
            _feedbackMsg    = '';
            _showResult     = false;
          });
          break;

        case 'partial':
          setState(() {
            _liveWords       = update.words;
            _currentPosition = update.currentPosition;
            _avgLatencyMs    = update.avgLatencyMs;
          });
          _scrollToCurrentWord();
          break;

        case 'result':
          setState(() {
            _finalResult = update.fullResult;
            _accuracy    = update.fullResult?.accuracyScore ?? 0;
            _feedbackMsg = update.fullResult?.feedbackMessage ?? '';
          });
          break;

        case 'complete':
          setState(() {
            _accuracy    = update.accuracy ?? 0;
            _showResult  = true;
          });
          break;

        case 'hint':
          setState(() => _hintWord = update.hint ?? '');
          _showHintSnackbar(update.hint ?? '');
          break;

        case 'error':
          _showErrorSnackbar(update.errorMsg ?? 'خطأ غير معروف');
          break;
      }
    });
  }

  Future<void> _startSession() async {
    await _ws.connect();
    await _ws.startSession(widget.surahNumber, widget.ayahNumber);
  }

  void _startFakeWaveform() {
    // Fake waveform animation — replace with real PCM amplitude in production
    _waveTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (_isRecording && mounted) {
        setState(() {
          for (int i = 0; i < _waveformData.length - 1; i++) {
            _waveformData[i] = _waveformData[i + 1];
          }
          _waveformData[_waveformData.length - 1] =
              math.Random().nextDouble() * 0.8 + 0.1;
        });
      } else if (mounted) {
        setState(() {
          for (int i = 0; i < _waveformData.length; i++) {
            _waveformData[i] *= 0.85; // decay
          }
        });
      }
    });
  }

  void _scrollToCurrentWord() {
    if (_currentPosition > 0 && _scrollCtrl.hasClients) {
      final offset = (_currentPosition * 60.0).clamp(
          0.0, _scrollCtrl.position.maxScrollExtent);
      _scrollCtrl.animateTo(offset,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut);
    }
  }

  // ── actions ─────────────────────────────────────────────────────────

  void _toggleRecording() {
    setState(() => _isRecording = !_isRecording);
    HapticFeedback.mediumImpact();
    if (_isRecording) {
      // In production: start mic recording, send PCM chunks via _ws.sendAudioChunk()
    } else {
      _ws.endSession();
    }
  }

  void _onTextSubmit() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    _ws.sendTextChunk(text);
  }

  void _onTextEndSession() {
    _ws.endSession();
    _textCtrl.clear();
  }

  void _onHintPressed() {
    HapticFeedback.lightImpact();
    _ws.requestHint();
  }

  void _showHintSnackbar(String word) {
    if (word.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('💡 تلميح: $word',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontFamily: 'Scheherazade')),
      backgroundColor: const Color(0xFF2D7D46),
      duration: const Duration(seconds: 3),
    ));
  }

  void _showErrorSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, textAlign: TextAlign.center),
      backgroundColor: Colors.red[700],
    ));
  }

  // ── build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF8F4EE),
      appBar: _buildAppBar(theme),
      body: Stack(
        children: [
          Column(
            children: [
              _buildStatusBar(),
              Expanded(child: _buildWordDisplay()),
              _buildWaveform(),
              _buildTextInput(),
              _buildControls(),
              const SizedBox(height: 16),
            ],
          ),
          if (_showResult && _finalResult != null)
            ResultOverlay(
              result: _finalResult!,
              onClose: () => setState(() => _showResult = false),
              onNextAyah: _nextAyah,
              onRetry: _retryAyah,
            ),
        ],
      ),
    );
  }

  AppBar _buildAppBar(ThemeData theme) {
    return AppBar(
      backgroundColor: const Color(0xFF1A5C3A),
      foregroundColor: Colors.white,
      centerTitle: true,
      title: Column(
        children: [
          Text('سورة ${widget.surahNumber} — آية ${widget.ayahNumber}',
              style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 16)),
          if (_avgLatencyMs > 0)
            Text('⚡ ${_avgLatencyMs.toStringAsFixed(0)} ms',
                style: const TextStyle(fontSize: 10, color: Colors.green)),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.lightbulb_outline),
          tooltip: 'تلميح',
          onPressed: _onHintPressed,
        ),
        IconButton(
          icon: const Icon(Icons.info_outline),
          onPressed: () => _showInfoDialog(),
        ),
      ],
    );
  }

  Widget _buildStatusBar() {
    Color color;
    String label;
    switch (_sessionState) {
      case SessionState.ready:      color = Colors.green;  label = '✅ جاهز'; break;
      case SessionState.listening:  color = Colors.blue;   label = '🎙 يستمع'; break;
      case SessionState.processing: color = Colors.orange; label = '⚙️ يعالج'; break;
      case SessionState.completed:  color = Colors.purple; label = '✔ مكتمل'; break;
      case SessionState.error:      color = Colors.red;    label = '❌ خطأ'; break;
      default:                      color = Colors.grey;   label = '⏳ يتصل'; break;
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6),
      color: color.withOpacity(0.15),
      child: Text(label,
          textAlign: TextAlign.center,
          style: TextStyle(color: color, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildWordDisplay() {
    if (_ayahWordsList.isEmpty) {
      return const Center(child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation(Color(0xFF1A5C3A))));
    }

    return SingleChildScrollView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.all(20),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          children: [
            // Ayah decorative header
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1A5C3A).withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF1A5C3A).withOpacity(0.2)),
              ),
              child: Text(
                _ayahText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 28,
                  height: 2.0,
                  color: Color(0xFF1A5C3A),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Live word chips
            Wrap(
              spacing: 8,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              textDirection: TextDirection.rtl,
              children: List.generate(_ayahWordsList.length, (i) {
                final wordText = _ayahWordsList[i];
                final pos      = i + 1;
                WordPartial? liveWord;
                for (final w in _liveWords) {
                  if (w.position == pos) { liveWord = w; break; }
                }

                String status = 'pending';
                double sim    = 0;
                if (liveWord != null) {
                  status = liveWord.status;
                  sim    = liveWord.similarity;
                }
                bool isCurrent = (pos == _currentPosition + 1);

                return QuranWordChip(
                  word:      wordText,
                  status:    status,
                  isCurrent: isCurrent,
                  similarity: sim,
                  position:  pos,
                );
              }),
            ),

            const SizedBox(height: 20),

            // Feedback message
            if (_feedbackMsg.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF9E6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber[300]!),
                ),
                child: Text(
                  _feedbackMsg,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Scheherazade', fontSize: 18,
                    color: Color(0xFF6B4F00),
                  ),
                ),
              ),

            // Accuracy chip
            if (_accuracy > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _buildAccuracyChip(_accuracy),
              ),

            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  Widget _buildAccuracyChip(double acc) {
    Color color = acc >= 90 ? Colors.green
                : acc >= 70 ? Colors.orange
                : Colors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        '${acc.toStringAsFixed(1)}% دقة',
        style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16),
      ),
    );
  }

  Widget _buildWaveform() {
    return Container(
      height: 80,
      color: Colors.black87,
      child: WaveformWidget(
        data: _waveformData,
        isActive: _isRecording,
        color: const Color(0xFF4CAF50),
      ),
    );
  }

  Widget _buildTextInput() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _textCtrl,
              textDirection: TextDirection.rtl,
              style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 18),
              decoration: InputDecoration(
                hintText: 'أدخل ما تحفظه...',
                hintTextDirection: TextDirection.rtl,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF1A5C3A)),
                ),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
              ),
              onSubmitted: (_) => _onTextSubmit(),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A5C3A),
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              padding: const EdgeInsets.all(14),
            ),
            onPressed: _onTextSubmit,
            child: const Icon(Icons.send, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Hint button
          _controlBtn(
            icon: Icons.tips_and_updates,
            label: 'تلميح',
            color: Colors.amber[700]!,
            onTap: _onHintPressed,
          ),

          // Record / Stop button
          GestureDetector(
            onTap: _toggleRecording,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _isRecording ? Colors.red : const Color(0xFF1A5C3A),
                boxShadow: [
                  BoxShadow(
                    color: (_isRecording ? Colors.red : const Color(0xFF1A5C3A))
                        .withOpacity(0.4),
                    blurRadius: _isRecording ? 20 : 8,
                    spreadRadius: _isRecording ? 4 : 0,
                  ),
                ],
              ),
              child: Icon(
                _isRecording ? Icons.stop : Icons.mic,
                color: Colors.white,
                size: 36,
              ),
            ),
          ),

          // Submit text button
          _controlBtn(
            icon: Icons.check_circle_outline,
            label: 'تأكيد',
            color: const Color(0xFF1A5C3A),
            onTap: _onTextEndSession,
          ),
        ],
      ),
    );
  }

  Widget _controlBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(children: [
        Container(
          width: 52, height: 52,
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            shape: BoxShape.circle,
            border: Border.all(color: color.withOpacity(0.3)),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: color, fontSize: 11)),
      ]),
    );
  }

  void _showInfoDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('معلومات التلاوة', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoRow('🟢 صحيح', 'الكلمة صحيحة تماماً'),
            _infoRow('🟡 قريب', 'قريب صوتياً — تحقق من النطق'),
            _infoRow('🔴 خطأ', 'الكلمة مختلفة'),
            _infoRow('⬜ ناقص', 'الكلمة لم تُذكر'),
            _infoRow('💡 تلميح', 'اضغط لكشف الكلمة التالية'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String icon, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text('$icon  $label',
        style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 15)),
  );

  void _nextAyah() {
    setState(() { _showResult = false; });
    // navigate to next ayah
    final next = widget.ayahNumber + 1;
    Navigator.pushReplacement(context, MaterialPageRoute(
      builder: (_) => RecitationScreenV2(
          surahNumber: widget.surahNumber, ayahNumber: next),
    ));
  }

  void _retryAyah() {
    setState(() {
      _showResult  = false;
      _finalResult = null;
      _liveWords   = [];
      _accuracy    = 0;
      _feedbackMsg = '';
      _textCtrl.clear();
    });
    _startSession();
  }
}
