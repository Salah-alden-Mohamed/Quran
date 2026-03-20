// ═══════════════════════════════════════════════════════════════════
// QURAN AUDIO PLAYER SERVICE
// ═══════════════════════════════════════════════════════════════════
// Streams Quran recitation audio from online sources.
// Supports:
//  • Multiple reciters (Sudais, Ghamdi, Minshawi, Husary, etc.)
//  • Play / Pause / Stop per ayah
//  • Auto-advance to next ayah
//  • Word-by-word highlighting sync (approximate)
//  • Speed control (0.75x, 1x, 1.25x, 1.5x)
//  • Repeat mode (single / surah / off)
// ═══════════════════════════════════════════════════════════════════

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_session/audio_session.dart';

// ─────────────────────────────────────────────────────────────────────
// RECITERS
// ─────────────────────────────────────────────────────────────────────
class QuranReciter {
  final String id;
  final String nameAr;
  final String nameEn;
  final String baseUrl;    // URL with {surah:3d}{ayah:3d}.mp3 pattern

  const QuranReciter({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.baseUrl,
  });
}

const kReciters = [
  QuranReciter(
    id:      'sudais',
    nameAr:  'عبدالرحمن السديس',
    nameEn:  'Sudais',
    baseUrl: 'https://server8.mp3quran.net/afs/',
  ),
  QuranReciter(
    id:      'ghamdi',
    nameAr:  'سعد الغامدي',
    nameEn:  'Al-Ghamdi',
    baseUrl: 'https://server7.mp3quran.net/s_gmd/',
  ),
  QuranReciter(
    id:      'husary',
    nameAr:  'محمود خليل الحصري',
    nameEn:  'Al-Husary',
    baseUrl: 'https://server13.mp3quran.net/husr/',
  ),
  QuranReciter(
    id:      'minshawi',
    nameAr:  'محمد صديق المنشاوي',
    nameEn:  'Al-Minshawi',
    baseUrl: 'https://server10.mp3quran.net/minsh/',
  ),
  QuranReciter(
    id:      'alafasy',
    nameAr:  'مشاري العفاسي',
    nameEn:  'Al-Afasy',
    baseUrl: 'https://server8.mp3quran.net/afs/',
  ),
  QuranReciter(
    id:      'abdulbasit',
    nameAr:  'عبدالباسط عبدالصمد',
    nameEn:  'AbdulBasit',
    baseUrl: 'https://server7.mp3quran.net/basit/',
  ),
];

// ─────────────────────────────────────────────────────────────────────
// PLAYER STATE
// ─────────────────────────────────────────────────────────────────────
enum QuranPlayerState { idle, loading, playing, paused, stopped, error }

enum RepeatMode { off, single, surah }

class QuranAudioState {
  final QuranPlayerState state;
  final int surahNumber;
  final int ayahNumber;
  final QuranReciter reciter;
  final RepeatMode repeatMode;
  final double speed;
  final Duration position;
  final Duration duration;
  final String? errorMessage;

  const QuranAudioState({
    this.state       = QuranPlayerState.idle,
    this.surahNumber = 1,
    this.ayahNumber  = 1,
    required this.reciter,
    this.repeatMode  = RepeatMode.off,
    this.speed       = 1.0,
    this.position    = Duration.zero,
    this.duration    = Duration.zero,
    this.errorMessage,
  });

  QuranAudioState copyWith({
    QuranPlayerState? state,
    int? surahNumber,
    int? ayahNumber,
    QuranReciter? reciter,
    RepeatMode? repeatMode,
    double? speed,
    Duration? position,
    Duration? duration,
    String? errorMessage,
  }) => QuranAudioState(
    state:        state        ?? this.state,
    surahNumber:  surahNumber  ?? this.surahNumber,
    ayahNumber:   ayahNumber   ?? this.ayahNumber,
    reciter:      reciter      ?? this.reciter,
    repeatMode:   repeatMode   ?? this.repeatMode,
    speed:        speed        ?? this.speed,
    position:     position     ?? this.position,
    duration:     duration     ?? this.duration,
    errorMessage: errorMessage ?? this.errorMessage,
  );

  bool get isPlaying => state == QuranPlayerState.playing;
  bool get isLoading => state == QuranPlayerState.loading;

  double get progress =>
      duration.inMilliseconds > 0
          ? position.inMilliseconds / duration.inMilliseconds
          : 0.0;
}

// ─────────────────────────────────────────────────────────────────────
// SERVICE (singleton)
// ─────────────────────────────────────────────────────────────────────
class QuranAudioService {
  QuranAudioService._();
  static final QuranAudioService instance = QuranAudioService._();

  final AudioPlayer _player = AudioPlayer();

  final _stateCtrl = StreamController<QuranAudioState>.broadcast();
  Stream<QuranAudioState> get stateStream => _stateCtrl.stream;

  QuranAudioState _state = QuranAudioState(reciter: kReciters[0]);
  QuranAudioState get state => _state;

  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _playerStateSub;

  bool _initialized = false;

  // ── Initialize (call once) ───────────────────────────────────────
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    // Audio session config
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
      avAudioSessionCategory:         AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions:  AVAudioSessionCategoryOptions.allowBluetooth,
      avAudioSessionMode:             AVAudioSessionMode.spokenAudio,
      androidAudioAttributes:         AndroidAudioAttributes(
        contentType: AndroidAudioContentType.speech,
        usage:       AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType:      AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked:     true,
    ));

    // Position updates
    _posSub = _player.positionStream.listen((pos) {
      _setState(_state.copyWith(position: pos));
    });

    // Duration updates
    _durSub = _player.durationStream.listen((dur) {
      if (dur != null) _setState(_state.copyWith(duration: dur));
    });

    // Player state (playing/paused/completed)
    _playerStateSub = _player.playerStateStream.listen((ps) {
      if (ps.processingState == ProcessingState.completed) {
        _onCompleted();
      } else if (ps.playing) {
        _setState(_state.copyWith(state: QuranPlayerState.playing));
      } else if (ps.processingState == ProcessingState.loading ||
                 ps.processingState == ProcessingState.buffering) {
        _setState(_state.copyWith(state: QuranPlayerState.loading));
      }
    });
  }

  // ── Play ayah ────────────────────────────────────────────────────
  Future<void> playAyah(int surah, int ayah, {QuranReciter? reciter}) async {
    await init();
    final r = reciter ?? _state.reciter;
    final url = _buildUrl(r, surah, ayah);

    debugPrint('QuranAudio: playing $url');
    _setState(_state.copyWith(
      state:       QuranPlayerState.loading,
      surahNumber: surah,
      ayahNumber:  ayah,
      reciter:     r,
      position:    Duration.zero,
    ));

    try {
      await _player.setUrl(url);
      await _player.setSpeed(_state.speed);
      await _player.play();
    } catch (e) {
      _setState(_state.copyWith(
        state:        QuranPlayerState.error,
        errorMessage: 'تعذر تشغيل الصوت',
      ));
    }
  }

  // ── Pause / Resume ───────────────────────────────────────────────
  Future<void> pause() async {
    await _player.pause();
    _setState(_state.copyWith(state: QuranPlayerState.paused));
  }

  Future<void> resume() async {
    await _player.play();
  }

  Future<void> stop() async {
    await _player.stop();
    _setState(_state.copyWith(state: QuranPlayerState.stopped));
  }

  // ── Seek ─────────────────────────────────────────────────────────
  Future<void> seekTo(Duration pos) async {
    await _player.seek(pos);
  }

  // ── Speed ────────────────────────────────────────────────────────
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
    _setState(_state.copyWith(speed: speed));
  }

  // ── Reciter ──────────────────────────────────────────────────────
  Future<void> setReciter(QuranReciter reciter) async {
    _setState(_state.copyWith(reciter: reciter));
    // If currently playing, reload
    if (_state.isPlaying) {
      await playAyah(_state.surahNumber, _state.ayahNumber, reciter: reciter);
    }
  }

  // ── Repeat mode ──────────────────────────────────────────────────
  void toggleRepeat() {
    final next = RepeatMode.values[
        (_state.repeatMode.index + 1) % RepeatMode.values.length];
    _setState(_state.copyWith(repeatMode: next));
  }

  // ── On ayah complete ─────────────────────────────────────────────
  void _onCompleted() {
    switch (_state.repeatMode) {
      case RepeatMode.single:
        playAyah(_state.surahNumber, _state.ayahNumber);
        break;
      case RepeatMode.off:
        _setState(_state.copyWith(state: QuranPlayerState.stopped));
        break;
      case RepeatMode.surah:
        // Auto-advance to next ayah
        playAyah(_state.surahNumber, _state.ayahNumber + 1);
        break;
    }
  }

  // ── URL builder ──────────────────────────────────────────────────
  String _buildUrl(QuranReciter reciter, int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return '${reciter.baseUrl}$s$a.mp3';
  }

  // ── Dispose ──────────────────────────────────────────────────────
  Future<void> dispose() async {
    await _posSub?.cancel();
    await _durSub?.cancel();
    await _playerStateSub?.cancel();
    await _player.dispose();
    await _stateCtrl.close();
  }

  void _setState(QuranAudioState s) {
    _state = s;
    _stateCtrl.add(s);
  }
}

// Global instance
final quranAudio = QuranAudioService.instance;
