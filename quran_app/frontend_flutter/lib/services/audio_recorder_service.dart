// ═══════════════════════════════════════════════════════════════════
// AUDIO RECORDER SERVICE — Real microphone → PCM chunks → WebSocket
// ═══════════════════════════════════════════════════════════════════
// Uses the `record` package for cross-platform audio capture.
// Streams PCM16 data every ~500ms to the WebSocket service.
// Handles permissions, amplitude monitoring (for waveform), cleanup.
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

// ─────────────────────────────────────────────────────────────────────
// STATE
// ─────────────────────────────────────────────────────────────────────
enum RecorderState { idle, permissionDenied, recording, paused, stopped, error }

// Amplitude sample for waveform display
class AmplitudeSample {
  final double value;    // 0.0 – 1.0 normalised
  final DateTime at;
  const AmplitudeSample(this.value, this.at);
}

// ─────────────────────────────────────────────────────────────────────
// SERVICE
// ─────────────────────────────────────────────────────────────────────
class AudioRecorderService {
  final AudioRecorder _recorder = AudioRecorder();

  // ── public streams ───────────────────────────────────────────────
  final _stateCtrl     = StreamController<RecorderState>.broadcast();
  final _amplitudeCtrl = StreamController<AmplitudeSample>.broadcast();
  final _chunkCtrl     = StreamController<Uint8List>.broadcast();

  Stream<RecorderState>    get states     => _stateCtrl.stream;
  Stream<AmplitudeSample>  get amplitudes => _amplitudeCtrl.stream;
  Stream<Uint8List>        get audioChunks => _chunkCtrl.stream;

  // ── internal state ───────────────────────────────────────────────
  RecorderState _state       = RecorderState.idle;
  RecorderState get state    => _state;
  bool get isRecording       => _state == RecorderState.recording;

  StreamSubscription<Uint8List>? _streamSub;
  Timer? _amplitudeTimer;
  double _lastAmplitude      = 0.0;
  String? _tempFilePath;

  // ── amplitude history (40 samples → waveform bars) ──────────────
  final List<double> waveform = List.filled(50, 0.0);

  // ─────────────────────────────────────────────────────────────────
  // PERMISSIONS
  // ─────────────────────────────────────────────────────────────────
  Future<bool> requestPermission() async {
    if (kIsWeb) return true; // browser handles its own permission
    final status = await Permission.microphone.request();
    if (status.isDenied || status.isPermanentlyDenied) {
      _setState(RecorderState.permissionDenied);
      return false;
    }
    return true;
  }

  Future<bool> hasPermission() async {
    if (kIsWeb) return true;
    return await Permission.microphone.isGranted;
  }

  // ─────────────────────────────────────────────────────────────────
  // START RECORDING — streams raw PCM16 audio
  // ─────────────────────────────────────────────────────────────────
  Future<bool> startRecording() async {
    try {
      // Check permission
      final hasPerms = await _recorder.hasPermission();
      if (!hasPerms) {
        final granted = await requestPermission();
        if (!granted) return false;
      }

      // Configure stream recording (PCM-16 mono 16kHz)
      final config = RecordConfig(
        encoder:    AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        bitRate:    128000,
        autoGain:   true,
        echoCancel: true,
        noiseSuppress: true,
      );

      // Start streaming
      final stream = await _recorder.startStream(config);
      _streamSub = stream.listen(
        (chunk) {
          if (_state == RecorderState.recording) {
            _chunkCtrl.add(Uint8List.fromList(chunk));
          }
        },
        onError: (e) => _setState(RecorderState.error),
        onDone:  () => _setState(RecorderState.stopped),
      );

      _setState(RecorderState.recording);
      _startAmplitudeMonitor();
      return true;
    } catch (e) {
      debugPrint('AudioRecorderService: startRecording error: $e');
      _setState(RecorderState.error);
      return false;
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // START FILE RECORDING — records full audio then returns file path
  // ─────────────────────────────────────────────────────────────────
  Future<bool> startFileRecording() async {
    try {
      final hasPerms = await _recorder.hasPermission();
      if (!hasPerms) {
        final granted = await requestPermission();
        if (!granted) return false;
      }

      final dir = await getTemporaryDirectory();
      _tempFilePath = '${dir.path}/quran_recitation_${DateTime.now().millisecondsSinceEpoch}.wav';

      await _recorder.start(
        RecordConfig(
          encoder:       AudioEncoder.wav,
          sampleRate:    16000,
          numChannels:   1,
          autoGain:      true,
          echoCancel:    true,
          noiseSuppress: true,
        ),
        path: _tempFilePath!,
      );

      _setState(RecorderState.recording);
      _startAmplitudeMonitor();
      return true;
    } catch (e) {
      debugPrint('AudioRecorderService: startFileRecording error: $e');
      _setState(RecorderState.error);
      return false;
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // STOP RECORDING
  // ─────────────────────────────────────────────────────────────────
  Future<String?> stopRecording() async {
    try {
      _stopAmplitudeMonitor();
      await _streamSub?.cancel();
      _streamSub = null;
      final path = await _recorder.stop();
      _setState(RecorderState.stopped);
      return path ?? _tempFilePath;
    } catch (e) {
      debugPrint('AudioRecorderService: stopRecording error: $e');
      _setState(RecorderState.error);
      return null;
    }
  }

  // ─────────────────────────────────────────────────────────────────
  // PAUSE / RESUME
  // ─────────────────────────────────────────────────────────────────
  Future<void> pauseRecording() async {
    if (_state != RecorderState.recording) return;
    await _recorder.pause();
    _stopAmplitudeMonitor();
    _setState(RecorderState.paused);
  }

  Future<void> resumeRecording() async {
    if (_state != RecorderState.paused) return;
    await _recorder.resume();
    _startAmplitudeMonitor();
    _setState(RecorderState.recording);
  }

  // ─────────────────────────────────────────────────────────────────
  // AMPLITUDE MONITOR → waveform data
  // ─────────────────────────────────────────────────────────────────
  void _startAmplitudeMonitor() {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = Timer.periodic(
      const Duration(milliseconds: 60),
      (_) async {
        if (!isRecording) return;
        try {
          final amp = await _recorder.getAmplitude();
          // amp.current is in dB: -160 to 0
          // Normalise to 0.0 – 1.0
          final raw     = amp.current;
          final clamped = raw.clamp(-60.0, 0.0);
          final norm    = (clamped + 60.0) / 60.0;
          // Smooth it slightly
          _lastAmplitude = (_lastAmplitude * 0.4) + (norm * 0.6);

          // Update waveform buffer
          for (int i = 0; i < waveform.length - 1; i++) {
            waveform[i] = waveform[i + 1];
          }
          waveform[waveform.length - 1] = _lastAmplitude;

          _amplitudeCtrl.add(AmplitudeSample(_lastAmplitude, DateTime.now()));
        } catch (_) {
          // Recorder might have stopped
        }
      },
    );
  }

  void _stopAmplitudeMonitor() {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = null;
    // Decay waveform to zero
    for (int i = 0; i < waveform.length; i++) {
      waveform[i] = 0.0;
    }
    _amplitudeCtrl.add(AmplitudeSample(0.0, DateTime.now()));
  }

  // ─────────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────────
  void _setState(RecorderState s) {
    _state = s;
    _stateCtrl.add(s);
  }

  Future<Uint8List?> readRecordedFile() async {
    if (_tempFilePath == null) return null;
    final file = File(_tempFilePath!);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  }

  Future<void> deleteTemp() async {
    if (_tempFilePath == null) return;
    try {
      final file = File(_tempFilePath!);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    _tempFilePath = null;
  }

  Future<void> dispose() async {
    _stopAmplitudeMonitor();
    await _streamSub?.cancel();
    await _recorder.dispose();
    await _stateCtrl.close();
    await _amplitudeCtrl.close();
    await _chunkCtrl.close();
  }
}
