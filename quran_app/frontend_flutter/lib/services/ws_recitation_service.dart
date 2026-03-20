// ═══════════════════════════════════════════════════════════════════
// WEBSOCKET RECITATION SERVICE v2
// ═══════════════════════════════════════════════════════════════════
// Manages real-time WebSocket to /ws/recitation/live
// Handles: connect, start session, stream audio/text chunks,
//          get partial results, hints, final scores
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as ws_status;

import 'api_service_v2.dart';

// ── Server URL ────────────────────────────────────────────────────────
const String _kWsUrl = 'ws://localhost:8000/ws/recitation/live';

enum SessionState {
  idle, connecting, ready, listening, processing, completed, error
}

class RecitationUpdate {
  final String                type;
  final List<WordPartial>     words;
  final int                   currentPosition;
  final int                   totalWords;
  final RecitationResultV2?   fullResult;
  final String?               hint;
  final String?               errorMsg;
  final double?               accuracy;
  final double                avgLatencyMs;

  const RecitationUpdate({
    required this.type,
    this.words           = const [],
    this.currentPosition = 0,
    this.totalWords      = 0,
    this.fullResult,
    this.hint,
    this.errorMsg,
    this.accuracy,
    this.avgLatencyMs    = 0,
  });
}

class WordPartial {
  final int    position;
  final String display;
  final String status;       // correct | almost_correct | wrong | missing
  final double similarity;

  const WordPartial({
    required this.position,
    required this.display,
    required this.status,
    required this.similarity,
  });

  factory WordPartial.fromJson(Map<String, dynamic> j) => WordPartial(
    position:   j['position'] ?? 0,
    display:    j['display'] ?? j['word'] ?? '',
    status:     j['status'] ?? 'missing',
    similarity: (j['similarity'] ?? j['confidence'] ?? 0).toDouble(),
  );
}

// ─────────────────────────────────────────────────────────────────────
// SERVICE
// ─────────────────────────────────────────────────────────────────────
class RecitationWebSocketService {
  WebSocketChannel?  _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;

  final _updateCtrl = StreamController<RecitationUpdate>.broadcast();
  final _stateCtrl  = StreamController<SessionState>.broadcast();

  Stream<RecitationUpdate> get updates => _updateCtrl.stream;
  Stream<SessionState>     get states  => _stateCtrl.stream;

  SessionState _state       = SessionState.idle;
  SessionState get state    => _state;

  // Cached session data
  String       _ayahText    = '';
  List<String> _words       = [];
  int          _totalWords  = 0;

  String       get ayahText   => _ayahText;
  List<String> get words      => _words;
  int          get totalWords => _totalWords;

  // ── Connect ──────────────────────────────────────────────────────
  Future<void> connect() async {
    if (_channel != null) return;   // already connected
    _setState(SessionState.connecting);
    try {
      _channel = WebSocketChannel.connect(Uri.parse(_kWsUrl));
      _sub = _channel!.stream.listen(
        _onMessage,
        onError: _onError,
        onDone:  _onDone,
        cancelOnError: false,
      );
      _setState(SessionState.idle);
    } catch (e) {
      debugPrint('WS connect error: $e');
      _setState(SessionState.error);
      _emitError('فشل الاتصال بالخادم: $e');
    }
  }

  // ── Start session ────────────────────────────────────────────────
  Future<void> startSession(int surah, int ayah, {String sessionId = ''}) async {
    if (_channel == null) await connect();
    _send({
      'type':       'start',
      'surah':      surah,
      'ayah':       ayah,
      'session_id': sessionId.isEmpty
          ? DateTime.now().millisecondsSinceEpoch.toString()
          : sessionId,
    });
  }

  // ── Send text chunk ──────────────────────────────────────────────
  void sendTextChunk(String text) {
    if (text.isEmpty) return;
    _send({'type': 'text_chunk', 'text': text});
    _setState(SessionState.processing);
  }

  // ── Send audio chunk (PCM16 bytes → base64) ──────────────────────
  void sendAudioChunk(Uint8List pcm16Data) {
    if (pcm16Data.isEmpty) return;
    final b64 = base64Encode(pcm16Data);
    _send({'type': 'audio_chunk', 'data': b64});
    _setState(SessionState.listening);
  }

  // ── Request hint ─────────────────────────────────────────────────
  void requestHint() => _send({'type': 'hint'});

  // ── End session ──────────────────────────────────────────────────
  void endSession({String? finalText}) {
    _send({
      'type': 'end',
      if (finalText != null && finalText.isNotEmpty) 'final_text': finalText,
    });
  }

  // ── Disconnect ───────────────────────────────────────────────────
  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close(ws_status.goingAway);
    _channel = null;
    _setState(SessionState.idle);
  }

  void dispose() {
    disconnect();
    _updateCtrl.close();
    _stateCtrl.close();
  }

  // ── Internal helpers ─────────────────────────────────────────────
  void _send(Map<String, dynamic> data) {
    try {
      _channel?.sink.add(jsonEncode(data));
    } catch (e) {
      debugPrint('WS send error: $e');
      _emitError('فشل الإرسال: $e');
    }
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = (msg['type'] as String? ?? '');

    switch (type) {
      case 'ready':
        _ayahText   = msg['ayah_text'] ?? msg['ayah_preview'] ?? '';
        _words      = List<String>.from(msg['words'] ?? []);
        _totalWords = msg['total_words'] ?? 0;
        _setState(SessionState.ready);
        _updateCtrl.add(RecitationUpdate(
          type:       'ready',
          totalWords: _totalWords,
        ));
        break;

      case 'partial':
        final wordList = (msg['words'] as List? ?? [])
            .map((w) => WordPartial.fromJson(w as Map<String, dynamic>))
            .toList();
        _updateCtrl.add(RecitationUpdate(
          type:            'partial',
          words:           wordList,
          currentPosition: msg['current_position'] ?? msg['position'] ?? 0,
          totalWords:      msg['total_words'] ?? _totalWords,
          avgLatencyMs:    (msg['avg_latency_ms'] ?? msg['latency_ms'] ?? 0).toDouble(),
        ));
        break;

      case 'result':
        try {
          final result = RecitationResultV2.fromJson(msg);
          _setState(SessionState.completed);
          _updateCtrl.add(RecitationUpdate(
            type:       'result',
            fullResult: result,
          ));
        } catch (e) {
          debugPrint('WS result parse error: $e');
        }
        break;

      case 'hint':
        _updateCtrl.add(RecitationUpdate(
          type: 'hint',
          hint: msg['word'] ?? msg['hint_word'] ?? '',
        ));
        break;

      case 'complete':
        _updateCtrl.add(RecitationUpdate(
          type:     'complete',
          accuracy: (msg['accuracy'] ?? msg['accuracy_score'] ?? 0).toDouble(),
        ));
        break;

      case 'error':
        _emitError(msg['message'] ?? msg['detail'] ?? 'خطأ غير معروف');
        break;

      case 'pong':
        // heartbeat response — ignore
        break;

      default:
        debugPrint('WS unknown message type: $type');
    }
  }

  void _onError(dynamic err) {
    debugPrint('WS error: $err');
    _setState(SessionState.error);
    _emitError('خطأ في الاتصال: $err');
    _channel = null;
    // Auto-reconnect after 3s
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (_state == SessionState.error) connect();
    });
  }

  void _onDone() {
    _channel = null;
    if (_state != SessionState.completed) {
      _setState(SessionState.idle);
    }
  }

  void _setState(SessionState s) {
    _state = s;
    _stateCtrl.add(s);
  }

  void _emitError(String msg) {
    _updateCtrl.add(RecitationUpdate(type: 'error', errorMsg: msg));
  }
}
