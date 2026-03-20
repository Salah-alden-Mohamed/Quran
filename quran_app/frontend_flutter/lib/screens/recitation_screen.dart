// ═══════════════════════════════════════════════════════════════════
// RECITATION SCREEN — Real-Time AI Recitation with Mushaf Layout
// ═══════════════════════════════════════════════════════════════════
// Features:
//  • REAL microphone recording via AudioRecorderService (PCM16)
//  • Audio chunks streamed every 500ms to WebSocket
//  • Mushaf Al-Madinah page layout as background
//  • Per-word color overlay (green/amber/red/grey)
//  • Live waveform from real mic amplitude
//  • Auto-scroll to current word
//  • Hint button (reveals next word)
//  • Smart Arabic feedback after each ayah
//  • Full result summary overlay
//  • Save progress to SharedPreferences
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../services/api_service_v2.dart';
import '../services/ws_recitation_service.dart';
import '../services/audio_recorder_service.dart';
import '../widgets/mushaf_page_widget.dart';
import '../widgets/waveform_widget.dart';

// ─────────────────────────────────────────────────────────────────────
// SCREEN
// ─────────────────────────────────────────────────────────────────────
class RecitationScreen extends StatefulWidget {
  final int surahNumber;
  final int ayahNumber;

  const RecitationScreen({
    super.key,
    this.surahNumber = 1,
    this.ayahNumber  = 1,
  });

  @override
  State<RecitationScreen> createState() => _RecitationScreenState();
}

class _RecitationScreenState extends State<RecitationScreen>
    with TickerProviderStateMixin {

  // ── Services ───────────────────────────────────────────────────────
  final _wsService  = RecitationWebSocketService();
  final _recorder   = AudioRecorderService();
  final _scrollCtrl = ScrollController();

  // ── Animation controllers ──────────────────────────────────────────
  late AnimationController _resultAnim;
  late Animation<double>   _resultSlide;

  // ── Ayah state ─────────────────────────────────────────────────────
  AyahData?          _ayahData;
  List<MushafWord>   _mushafWords = [];
  bool               _loadingAyah = true;
  String             _surahName   = '';

  // ── Session state ──────────────────────────────────────────────────
  SessionState _sessionState      = SessionState.idle;
  int          _currentPosition   = 0;
  int          _totalWords        = 0;
  String       _feedbackMsg       = '';
  double       _accuracy          = 0;
  double       _avgLatencyMs      = 0;
  String       _hintWord          = '';
  bool         _showResult        = false;
  Map<String, dynamic>? _finalResult;

  // ── Waveform ───────────────────────────────────────────────────────
  List<double> _waveData = List.filled(50, 0.0);

  // ── Text input mode (fallback for no mic) ─────────────────────────
  final _textCtrl     = TextEditingController();
  bool  _textMode     = false;
  bool  _permDenied   = false;

  // ── Stream subscriptions ───────────────────────────────────────────
  StreamSubscription<RecitationUpdate>? _updateSub;
  StreamSubscription<SessionState>?     _stateSub;
  StreamSubscription<AmplitudeSample>?  _ampSub;
  StreamSubscription<Uint8List>?        _chunkSub;

  // ─────────────────────────────────────────────────────────────────
  // LIFECYCLE
  // ─────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();

    _resultAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _resultSlide = CurvedAnimation(parent: _resultAnim, curve: Curves.easeOutBack);

    _subscribeStreams();
    _loadAyah();
    _initSession();
  }

  @override
  void dispose() {
    _resultAnim.dispose();
    _updateSub?.cancel();
    _stateSub?.cancel();
    _ampSub?.cancel();
    _chunkSub?.cancel();
    _wsService.dispose();
    _recorder.dispose();
    _scrollCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────
  // INITIALIZATION
  // ─────────────────────────────────────────────────────────────────
  Future<void> _loadAyah() async {
    try {
      final data = await apiV2.getAyah(widget.surahNumber, widget.ayahNumber);
      final surahs = await apiV2.getSurahNameOnly(widget.surahNumber);
      if (!mounted) return;
      setState(() {
        _ayahData   = data;
        _surahName  = surahs;
        _totalWords = data.totalWords;
        _loadingAyah = false;
        _buildMushafWords(data);
      });
    } catch (e) {
      if (mounted) setState(() => _loadingAyah = false);
    }
  }

  void _buildMushafWords(AyahData data) {
    _mushafWords = data.words.asMap().entries.map((e) {
      return MushafWord(
        text:       e.value,
        ayahNumber: widget.ayahNumber,
        wordIndex:  e.key,
        isAyahEnd:  e.key == data.words.length - 1,
        status:     WordStatus.pending,
      );
    }).toList();
  }

  Future<void> _initSession() async {
    await _wsService.connect();
    await _wsService.startSession(widget.surahNumber, widget.ayahNumber);
  }

  void _subscribeStreams() {
    // WebSocket state
    _stateSub = _wsService.states.listen((s) {
      if (mounted) setState(() => _sessionState = s);
    });

    // WebSocket updates
    _updateSub = _wsService.updates.listen((update) {
      if (!mounted) return;
      switch (update.type) {
        case 'ready':
          setState(() {
            _totalWords      = update.totalWords;
            _currentPosition = 0;
            _hintWord        = '';
            _feedbackMsg     = '';
            _showResult      = false;
            _resetWordColors();
          });
          break;

        case 'partial':
          setState(() {
            _currentPosition = update.currentPosition;
            _avgLatencyMs    = update.avgLatencyMs;
            _applyWordStatuses(update.words);
          });
          _scrollToWord(_currentPosition);
          break;

        case 'result':
          final r = update.fullResult;
          if (r != null) {
            setState(() {
              _accuracy     = r.accuracyScore;
              _feedbackMsg  = r.feedbackMessage;
              _finalResult  = r.toRawJson();
            });
          }
          break;

        case 'complete':
          setState(() {
            _accuracy   = update.accuracy ?? 0;
            _showResult = true;
          });
          _resultAnim.forward();
          _saveProgress();
          break;

        case 'hint':
          setState(() => _hintWord = update.hint ?? '');
          _showHintSnackbar(update.hint ?? '');
          break;

        case 'error':
          _showErrorSnackbar(update.errorMsg ?? 'خطأ في الاتصال');
          break;
      }
    });

    // Microphone amplitude → waveform
    _ampSub = _recorder.amplitudes.listen((sample) {
      if (!mounted) return;
      setState(() {
        for (int i = 0; i < _waveData.length - 1; i++) {
          _waveData[i] = _waveData[i + 1];
        }
        _waveData[_waveData.length - 1] = sample.value;
      });
    });

    // Audio chunks → WebSocket
    _chunkSub = _recorder.audioChunks.listen((chunk) {
      _wsService.sendAudioChunk(chunk);
    });
  }

  // ─────────────────────────────────────────────────────────────────
  // WORD STATUS
  // ─────────────────────────────────────────────────────────────────
  void _resetWordColors() {
    _mushafWords = _mushafWords.map((w) => w.copyWith(
      status: WordStatus.pending,
    )).toList();
  }

  void _applyWordStatuses(List<WordPartial> partials) {
    final Map<int, WordPartial> byPosition = {};
    for (final p in partials) {
      byPosition[p.position - 1] = p;
    }

    _mushafWords = _mushafWords.asMap().entries.map((e) {
      final partial = byPosition[e.key];
      if (partial != null) {
        return e.value.copyWith(
          status: _mapStatus(partial.status),
          confidence: partial.similarity,
        );
      }
      return e.value;
    }).toList();
  }

  WordStatus _mapStatus(String s) {
    switch (s) {
      case 'correct':       return WordStatus.correct;
      case 'almost_correct': return WordStatus.almostCorrect;
      case 'wrong':         return WordStatus.wrong;
      case 'missing':       return WordStatus.missing;
      default:              return WordStatus.pending;
    }
  }

  void _scrollToWord(int position) {
    if (position > 0 && _scrollCtrl.hasClients) {
      // Approximate: each line is ~2 words at large font, ~80px per line
      final offset = (position / 2 * 85.0).clamp(
          0.0, _scrollCtrl.position.maxScrollExtent);
      _scrollCtrl.animateTo(offset,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut);
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // RECORDING CONTROL
  // ─────────────────────────────────────────────────────────────────
  Future<void> _toggleRecording() async {
    HapticFeedback.mediumImpact();

    if (_recorder.isRecording) {
      // Stop
      await _recorder.stopRecording();
      _wsService.endSession();
      setState(() => _sessionState = SessionState.processing);
    } else {
      // Start — request permission first
      final hasPerms = await _recorder.hasPermission();
      if (!hasPerms) {
        final granted = await _recorder.requestPermission();
        if (!granted) {
          setState(() => _permDenied = true);
          _showPermissionDialog();
          return;
        }
      }

      final ok = await _recorder.startRecording();
      if (ok) {
        setState(() => _sessionState = SessionState.listening);
        // Reconnect WS session
        if (_sessionState == SessionState.idle ||
            _sessionState == SessionState.completed) {
          await _wsService.startSession(widget.surahNumber, widget.ayahNumber);
        }
      } else {
        _showErrorSnackbar('تعذر تشغيل الميكروفون');
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.pageBackground,
      appBar: _buildAppBar(),
      body: Stack(
        children: [
          // ── Main content ─────────────────────────────────────────
          Column(
            children: [
              // Status bar
              _buildStatusBar(),
              // Mushaf page (scrollable)
              Expanded(child: _buildMushafArea()),
              // Waveform
              _buildWaveformBar(),
              // Text input mode
              if (_textMode) _buildTextInput(),
              // Controls
              _buildControlBar(),
              SizedBox(height: MediaQuery.of(context).padding.bottom + 8),
            ],
          ),
          // ── Result overlay ───────────────────────────────────────
          if (_showResult) _buildResultOverlay(),
        ],
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      backgroundColor: MushafColors.headerGreenDark,
      foregroundColor: Colors.white,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_rounded),
        onPressed: () => Navigator.pop(context),
      ),
      title: Column(
        children: [
          Text(
            '$_surahName — آية ${widget.ayahNumber}',
            style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 17),
          ),
          if (_avgLatencyMs > 0)
            Text(
              '⚡ ${_avgLatencyMs.toStringAsFixed(0)} ms',
              style: const TextStyle(fontSize: 9, color: Colors.greenAccent),
            ),
        ],
      ),
      actions: [
        // Hint button
        IconButton(
          icon: const Icon(Icons.tips_and_updates_rounded),
          tooltip: 'تلميح',
          onPressed: () {
            HapticFeedback.lightImpact();
            _wsService.requestHint();
          },
        ),
        // Text mode toggle
        IconButton(
          icon: Icon(_textMode ? Icons.keyboard_hide : Icons.keyboard_rounded),
          tooltip: _textMode ? 'إخفاء لوحة المفاتيح' : 'الكتابة يدوياً',
          onPressed: () => setState(() => _textMode = !_textMode),
        ),
      ],
    );
  }

  // ── Status bar ─────────────────────────────────────────────────────
  Widget _buildStatusBar() {
    Color c;
    String label;
    IconData ic;
    switch (_sessionState) {
      case SessionState.ready:
        c = MushafColors.wordCorrect; label = 'جاهز للتلاوة'; ic = Icons.check_circle_outline;
        break;
      case SessionState.listening:
        c = Colors.blue[700]!; label = 'يستمع إلى تلاوتك...'; ic = Icons.mic_rounded;
        break;
      case SessionState.processing:
        c = MushafColors.wordAlmost; label = 'يحلل التلاوة...'; ic = Icons.psychology_rounded;
        break;
      case SessionState.completed:
        c = MushafColors.headerGreen; label = 'اكتمل التحليل'; ic = Icons.done_all_rounded;
        break;
      case SessionState.error:
        c = MushafColors.wordWrong; label = 'خطأ في الاتصال'; ic = Icons.error_outline;
        break;
      default:
        c = MushafColors.textLight; label = 'يتصل...'; ic = Icons.wifi_rounded;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      color: c.withOpacity(0.1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(ic, color: c, size: 14),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              color: c,
              fontWeight: FontWeight.bold)),
          if (_accuracy > 0) ...[
            const SizedBox(width: 16),
            Text(
              '${_accuracy.toStringAsFixed(0)}%',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: _accuracy >= 90 ? MushafColors.wordCorrect : MushafColors.wordAlmost),
            ),
          ],
        ],
      ),
    );
  }

  // ── Mushaf page area ───────────────────────────────────────────────
  Widget _buildMushafArea() {
    if (_loadingAyah) {
      return const Center(child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation(MushafColors.headerGreen)));
    }

    return SingleChildScrollView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          // Mushaf page with highlighted words
          MushafPageWidget(
            words:            _mushafWords,
            surahName:        _surahName.isNotEmpty ? _surahName : 'سورة ${widget.surahNumber}',
            surahNameEn:      _ayahData?.surahName ?? '',
            surahNumber:      widget.surahNumber,
            pageNumber:       _ayahData?.page ?? 1,
            juzNumber:        _ayahData?.juz ?? 1,
            showBismillah:    widget.surahNumber != 9 && widget.ayahNumber == 1,
            currentWordIndex: _currentPosition,
            isReciting:       _recorder.isRecording,
          ),

          const SizedBox(height: 12),

          // Feedback message
          if (_feedbackMsg.isNotEmpty)
            FeedbackCard(message: _feedbackMsg, accuracy: _accuracy),

          // Hint display
          if (_hintWord.isNotEmpty)
            _buildHintCard(),

          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildHintCard() {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: MushafColors.accentGoldBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MushafColors.borderGold.withOpacity(0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.tips_and_updates_rounded,
              color: MushafColors.borderGold, size: 18),
          const SizedBox(width: 10),
          Text(
            _hintWord,
            style: const TextStyle(
              fontFamily: 'Scheherazade',
              fontSize: 24,
              color: MushafColors.headerGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ── Waveform bar ───────────────────────────────────────────────────
  Widget _buildWaveformBar() {
    return Container(
      height: 64,
      color: MushafColors.headerGreenDark,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          // Mic status icon
          Icon(
            _recorder.isRecording ? Icons.graphic_eq_rounded : Icons.mic_off_rounded,
            color: _recorder.isRecording
                ? Colors.greenAccent
                : Colors.white24,
            size: 20,
          ),
          const SizedBox(width: 8),
          // Waveform
          Expanded(
            child: WaveformWidget(
              data:     _waveData,
              isActive: _recorder.isRecording,
              color:    _recorder.isRecording
                  ? Colors.greenAccent
                  : Colors.white24,
              height:   48,
              barWidth: 2.5,
              barSpacing: 1.5,
            ),
          ),
          const SizedBox(width: 8),
          // Word position indicator
          if (_totalWords > 0)
            Text(
              '$_currentPosition/$_totalWords',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: Colors.white54,
              ),
            ),
        ],
      ),
    );
  }

  // ── Text input ─────────────────────────────────────────────────────
  Widget _buildTextInput() {
    return Container(
      color: MushafColors.pageBackground,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller:  _textCtrl,
              textDirection: TextDirection.rtl,
              style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 18),
              decoration: InputDecoration(
                hintText: 'اكتب ما تتلوه...',
                hintTextDirection: TextDirection.rtl,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: MushafColors.headerGreen),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: MushafColors.headerGreen, width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onSubmitted: (_) => _submitText(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: MushafColors.headerGreen,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.send_rounded),
            onPressed: _submitText,
          ),
        ],
      ),
    );
  }

  void _submitText() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    _wsService.sendTextChunk(text);
    setState(() => _sessionState = SessionState.processing);
  }

  void _submitTextEnd() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      _wsService.endSession();
    } else {
      _wsService.sendTextChunk(text);
      _wsService.endSession();
    }
    _textCtrl.clear();
  }

  // ── Control bar ────────────────────────────────────────────────────
  Widget _buildControlBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Retry
          _controlBtn(
            icon:  Icons.refresh_rounded,
            label: 'إعادة',
            color: MushafColors.headerGreen,
            onTap: _retryAyah,
          ),

          // Main record button
          RecordingButton(
            isRecording: _recorder.isRecording,
            onTap:       _toggleRecording,
            size:        72,
          ),

          // Submit text if in text mode, else next ayah
          _textMode
              ? _controlBtn(
                  icon: Icons.check_circle_rounded,
                  label: 'تأكيد',
                  color: MushafColors.headerGreen,
                  onTap: _submitTextEnd,
                )
              : _controlBtn(
                  icon: Icons.skip_next_rounded,
                  label: 'التالية',
                  color: MushafColors.textLight,
                  onTap: _nextAyah,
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52, height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withOpacity(0.1),
              border: Border.all(color: color.withOpacity(0.3)),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(
              fontFamily: 'Cairo', fontSize: 11, color: color)),
        ],
      ),
    );
  }

  // ── Result overlay ─────────────────────────────────────────────────
  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () {},  // Prevent closing by accident
        child: Container(
          color: Colors.black54,
          alignment: Alignment.bottomCenter,
          child: ScaleTransition(
            scale: _resultSlide,
            child: Container(
              margin: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: MushafColors.pageBackground,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: MushafColors.borderGold.withOpacity(0.5),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Ornament
                    const Text('﴿ ✦ ﴾',
                        style: TextStyle(fontSize: 14, color: MushafColors.borderGold,
                            letterSpacing: 4)),
                    const SizedBox(height: 12),

                    // Accuracy ring
                    AccuracyRing(accuracy: _accuracy, size: 100),
                    const SizedBox(height: 12),

                    // Feedback
                    if (_feedbackMsg.isNotEmpty)
                      Text(
                        _feedbackMsg,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'Scheherazade',
                          fontSize: 20,
                          height: 1.6,
                          color: MushafColors.textPrimary,
                        ),
                      ),
                    const SizedBox(height: 20),

                    // Word results
                    if (_finalResult != null) _buildWordResults(),
                    const SizedBox(height: 20),

                    // Action buttons
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: MushafColors.headerGreen,
                              side: const BorderSide(color: MushafColors.headerGreen),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: _retryAyah,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('إعادة',
                                style: TextStyle(fontFamily: 'Cairo')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: MushafColors.headerGreen,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: _nextAyah,
                            icon: const Icon(Icons.arrow_back_rounded,
                                color: Colors.white, size: 18),
                            label: const Text('الآية التالية',
                                style: TextStyle(
                                    fontFamily: 'Cairo', color: Colors.white)),
                          ),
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

  Widget _buildWordResults() {
    final words = (_finalResult?['word_results'] as List?) ?? [];
    if (words.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(maxHeight: 180),
      child: SingleChildScrollView(
        child: Column(
          children: words.map<Widget>((w) {
            final status = w['status'] ?? 'missing';
            Color c;
            IconData ic;
            switch (status) {
              case 'correct':       c = MushafColors.wordCorrect; ic = Icons.check_circle; break;
              case 'almost_correct': c = MushafColors.wordAlmost; ic = Icons.circle_outlined; break;
              case 'wrong':         c = MushafColors.wordWrong;   ic = Icons.cancel_rounded; break;
              default:              c = MushafColors.wordMissing; ic = Icons.remove_circle_outline;
            }
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(ic, color: c, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      w['word'] ?? '',
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 18,
                        color: c,
                      ),
                    ),
                  ),
                  if (w['confidence'] != null)
                    Text(
                      '${((w['confidence'] as num) * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10,
                        color: c,
                      ),
                    ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  // ACTIONS
  // ─────────────────────────────────────────────────────────────────
  void _retryAyah() {
    setState(() {
      _showResult    = false;
      _finalResult   = null;
      _accuracy      = 0;
      _feedbackMsg   = '';
      _hintWord      = '';
      _currentPosition = 0;
      _resetWordColors();
    });
    _resultAnim.reverse();
    _initSession();
  }

  void _nextAyah() {
    _resultAnim.reverse().then((_) {
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(
        builder: (_) => RecitationScreen(
          surahNumber: widget.surahNumber,
          ayahNumber:  widget.ayahNumber + 1,
        ),
      ));
    });
  }

  Future<void> _saveProgress() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('last_surah', widget.surahNumber);
    await prefs.setInt('last_ayah', widget.ayahNumber);
    await prefs.setString('last_surah_name', _surahName);
    final total = (prefs.getInt('total_attempts') ?? 0) + 1;
    await prefs.setInt('total_attempts', total);
    await prefs.setDouble('today_accuracy', _accuracy);
  }

  void _showHintSnackbar(String word) {
    if (word.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        '💡 تلميح: $word',
        textAlign: TextAlign.center,
        style: const TextStyle(fontFamily: 'Scheherazade', fontSize: 22),
      ),
      backgroundColor: MushafColors.headerGreenDark,
      duration: const Duration(seconds: 4),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _showErrorSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, textAlign: TextAlign.center),
      backgroundColor: MushafColors.wordWrong,
      behavior: SnackBarBehavior.floating,
    ));
  }

  void _showPermissionDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('الميكروفون محظور',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Scheherazade', fontSize: 20)),
        content: const Text(
          'لتفعيل التلاوة الصوتية، يرجى السماح للتطبيق باستخدام الميكروفون من إعدادات الجهاز.\n\n'
          'يمكنك أيضاً استخدام وضع الكتابة بالضغط على أيقونة لوحة المفاتيح.',
          textAlign: TextAlign.right,
          textDirection: TextDirection.rtl,
          style: TextStyle(fontFamily: 'Cairo', fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () { Navigator.pop(context); setState(() => _textMode = true); },
            child: const Text('وضع الكتابة', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: MushafColors.headerGreen),
            onPressed: () { Navigator.pop(context); },
            child: const Text('حسناً', style: TextStyle(color: Colors.white, fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }
}
