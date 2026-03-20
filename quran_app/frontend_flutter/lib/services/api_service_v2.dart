// ═══════════════════════════════════════════════════════════════════
// API SERVICE v2 — Complete HTTP client for Quran AI backend
// ═══════════════════════════════════════════════════════════════════
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// ── Server config ────────────────────────────────────────────────────
// In production: replace with your actual server URL
const String kApiBase = 'http://localhost:8000';

class ApiException implements Exception {
  final int    statusCode;
  final String message;
  const ApiException(this.statusCode, this.message);
  @override
  String toString() => 'ApiException($statusCode): $message';
}

// ─────────────────────────────────────────────────────────────────────
// MODELS
// ─────────────────────────────────────────────────────────────────────

class SurahInfo {
  final int    number;
  final String name;
  final String nameEn;
  final String englishName;
  final String transliteration;
  final int    numberOfAyahs;
  final int    ayahCount;
  final String revelationType;
  final int    page;          // starting page in mushaf

  const SurahInfo({
    required this.number,
    required this.name,
    required this.nameEn,
    required this.englishName,
    required this.transliteration,
    required this.numberOfAyahs,
    required this.ayahCount,
    required this.revelationType,
    required this.page,
  });

  factory SurahInfo.fromJson(Map<String, dynamic> j) => SurahInfo(
    number:          j['number']          ?? 0,
    name:            j['name']            ?? '',
    nameEn:          j['englishName']     ?? j['name_en'] ?? '',
    englishName:     j['englishName']     ?? '',
    transliteration: j['englishNameTranslation'] ?? j['englishName'] ?? '',
    numberOfAyahs:   j['numberOfAyahs']   ?? j['ayah_count'] ?? 0,
    ayahCount:       j['numberOfAyahs']   ?? j['ayah_count'] ?? 0,
    revelationType:  j['revelationType']  ?? j['type'] ?? 'meccan',
    page:            j['page']            ?? j['start_page'] ?? 1,
  );
}

class AyahPageData {
  final int          surahNumber;
  final String       surahName;
  final String       surahNameEn;
  final int          ayahNumber;
  final String       text;
  final List<String> words;
  final int          juz;
  final int?         hizb;
  final int          page;

  const AyahPageData({
    required this.surahNumber,
    required this.surahName,
    required this.surahNameEn,
    required this.ayahNumber,
    required this.text,
    required this.words,
    required this.juz,
    this.hizb,
    required this.page,
  });

  factory AyahPageData.fromJson(Map<String, dynamic> j) => AyahPageData(
    surahNumber: j['surah']       ?? j['surah_number'] ?? 0,
    surahName:   j['surah_name']  ?? '',
    surahNameEn: j['surah_name_en'] ?? '',
    ayahNumber:  j['ayah']        ?? j['ayah_number'] ?? 0,
    text:        j['text']        ?? '',
    words:       List<String>.from(j['words'] ?? []),
    juz:         j['juz']         ?? 1,
    hizb:        j['hizb'],
    page:        j['page']        ?? 1,
  );
}

class PageData {
  final int             pageNumber;
  final List<AyahPageData> ayahs;

  const PageData({required this.pageNumber, required this.ayahs});
}

class AyahData {
  final int          surah;
  final int          ayah;
  final String       text;
  final List<String> words;
  final List<String> wordsNorm;
  final int          totalWords;
  final int?         juz;
  final int?         page;
  final String       surahName;
  final String       surahName_en;

  const AyahData({
    required this.surah,
    required this.ayah,
    required this.text,
    required this.words,
    required this.wordsNorm,
    required this.totalWords,
    this.juz,
    this.page,
    required this.surahName,
    this.surahName_en = '',
  });

  String get surahNameEn => surahName_en;

  factory AyahData.fromJson(Map<String, dynamic> j) {
    final rawWords = List<String>.from(j['words'] ?? []);
    // Strip BOM from first word
    final cleanWords = rawWords.map((w) =>
        w.startsWith('\uFEFF') ? w.substring(1) : w).toList();

    return AyahData(
      surah:       j['surah']       ?? 0,
      ayah:        j['ayah']        ?? 0,
      text:        j['text']        ?? '',
      words:       cleanWords,
      wordsNorm:   List<String>.from(j['words_norm'] ?? j['words_normalized'] ?? []),
      totalWords:  j['total_words'] ?? cleanWords.length,
      juz:         j['juz'],
      page:        j['page'],
      surahName:   j['surah_name']    ?? '',
      surahName_en: j['surah_name_en'] ?? '',
    );
  }
}

class RecitationResultV2 {
  final double              accuracyScore;
  final String              feedbackMessage;
  final List<WordResultV2>  wordResults;
  final int                 correct;
  final int                 totalWords;
  final String              engineVersion;
  final String?             nextHint;
  final int                 latencyMs;

  const RecitationResultV2({
    required this.accuracyScore,
    required this.feedbackMessage,
    required this.wordResults,
    required this.correct,
    required this.totalWords,
    required this.engineVersion,
    this.nextHint,
    this.latencyMs = 0,
  });

  factory RecitationResultV2.fromJson(Map<String, dynamic> j) =>
    RecitationResultV2(
      accuracyScore:   (j['accuracy_score'] ?? 0).toDouble(),
      feedbackMessage: j['feedback_message'] ?? '',
      wordResults:     (j['word_results'] as List? ?? [])
          .map((w) => WordResultV2.fromJson(w as Map<String, dynamic>))
          .toList(),
      correct:       j['correct']        ?? 0,
      totalWords:    j['total_words']    ?? 0,
      engineVersion: j['engine_version'] ?? 'v2',
      nextHint:      j['next_hint'],
      latencyMs:     j['latency_ms']     ?? 0,
    );

  Map<String, dynamic> toRawJson() => {
    'accuracy_score':   accuracyScore,
    'feedback_message': feedbackMessage,
    'word_results':     wordResults.map((w) => w.toJson()).toList(),
    'correct':          correct,
    'total_words':      totalWords,
    'engine_version':   engineVersion,
    'next_hint':        nextHint,
    'latency_ms':       latencyMs,
  };
}

class WordResultV2 {
  final String  word;
  final String  userWord;
  final String  status;       // correct | almost_correct | wrong | missing
  final double  confidence;
  final String? errorType;
  final String? layerUsed;
  final String  feedback;

  const WordResultV2({
    required this.word,
    required this.userWord,
    required this.status,
    required this.confidence,
    this.errorType,
    this.layerUsed,
    required this.feedback,
  });

  factory WordResultV2.fromJson(Map<String, dynamic> j) => WordResultV2(
    word:       j['word']       ?? '',
    userWord:   j['user_word']  ?? '',
    status:     j['status']     ?? 'missing',
    confidence: (j['confidence'] ?? 0).toDouble(),
    errorType:  j['error_type'],
    layerUsed:  j['layer_used'],
    feedback:   j['feedback']   ?? '',
  );

  Map<String, dynamic> toJson() => {
    'word':       word,
    'user_word':  userWord,
    'status':     status,
    'confidence': confidence,
    'error_type': errorType,
    'layer_used': layerUsed,
    'feedback':   feedback,
  };
}

// ─────────────────────────────────────────────────────────────────────
// SERVICE
// ─────────────────────────────────────────────────────────────────────
class ApiServiceV2 {
  final String   baseUrl;
  final Duration timeout;

  // Cached counts for display
  int _totalSurahsCached = 114;
  int _totalAyahsCached  = 6236;
  int get totalSurahsCached => _totalSurahsCached;
  int get totalAyahsCached  => _totalAyahsCached;

  // Surah name cache
  final Map<int, String> _surahNames = {};

  // Simple in-memory page cache
  final Map<int, PageData> _pageCache = {};

  const ApiServiceV2({
    this.baseUrl = kApiBase,
    this.timeout = const Duration(seconds: 10),
  });

  // ── Helpers ──────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _get(String path) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final res = await http.get(uri).timeout(timeout);
      if (res.statusCode != 200) {
        throw ApiException(res.statusCode, res.body);
      }
      return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('API GET $path error: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final res = await http.post(
        uri,
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(body),
      ).timeout(timeout);
      if (res.statusCode != 200) {
        throw ApiException(res.statusCode, res.body);
      }
      return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('API POST $path error: $e');
      rethrow;
    }
  }

  // ── Health ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getHealth() async {
    final d = await _get('/health');
    final store = d['services']?['quran_store'] ?? {};
    _totalSurahsCached = store['surahs'] ?? 114;
    _totalAyahsCached  = store['ayahs']  ?? 6236;
    return d;
  }

  // ── Quran Data ───────────────────────────────────────────────────

  Future<List<SurahInfo>> getSurahs() async {
    final d = await _get('/api/v2/quran/surahs');
    final list = d['surahs'] as List? ?? [];
    final surahs = list.map((s) => SurahInfo.fromJson(s as Map<String, dynamic>)).toList();
    // Cache surah names
    for (final s in surahs) {
      _surahNames[s.number] = s.name;
    }
    return surahs;
  }

  Future<Map<String, dynamic>> getSurah(int number) async {
    final d = await _get('/api/v2/quran/surah/$number');
    // Cache name
    final surah = d['surah'] as Map<String, dynamic>? ?? d;
    if (surah['name'] != null) _surahNames[number] = surah['name'];
    return surah;
  }

  Future<String> getSurahNameOnly(int number) async {
    if (_surahNames.containsKey(number)) return _surahNames[number]!;
    try {
      final d = await getSurah(number);
      return _surahNames[number] ?? d['name'] ?? 'سورة $number';
    } catch (_) {
      return 'سورة $number';
    }
  }

  Future<AyahData> getAyah(int surah, int ayah) async {
    final d = await _get('/api/v2/quran/ayah/$surah/$ayah');
    return AyahData.fromJson(d);
  }

  /// Get all ayahs on a specific Mushaf page (1–604)
  Future<PageData> getPage(int pageNum) async {
    if (_pageCache.containsKey(pageNum)) {
      return _pageCache[pageNum]!;
    }

    try {
      final d = await _get('/api/v2/quran/page/$pageNum');
      final ayahList = (d['ayahs'] as List? ?? [])
          .map((a) => AyahPageData.fromJson(a as Map<String, dynamic>))
          .toList();
      final pd = PageData(pageNumber: pageNum, ayahs: ayahList);
      _pageCache[pageNum] = pd;
      return pd;
    } catch (e) {
      // If page API not available, fall back to generating from single ayahs
      debugPrint('getPage fallback: $e');
      return _getPageFallback(pageNum);
    }
  }

  /// Fallback: generates fake page data from surah/ayah calculation
  Future<PageData> _getPageFallback(int pageNum) async {
    // Approximate surah/ayah from page number using static page map
    final (surah, startAyah) = _pageToSurahAyah(pageNum);
    final ayahs = <AyahPageData>[];

    try {
      // Load up to 10 ayahs for this page
      for (int i = 0; i < 10; i++) {
        try {
          final a = await getAyah(surah, startAyah + i);
          ayahs.add(AyahPageData(
            surahNumber: a.surah,
            surahName:   a.surahName,
            surahNameEn: a.surahNameEn,
            ayahNumber:  a.ayah,
            text:        a.text,
            words:       a.words,
            juz:         a.juz ?? 1,
            page:        a.page ?? pageNum,
          ));
        } catch (_) {
          break;
        }
      }
    } catch (_) {}

    final pd = PageData(pageNumber: pageNum, ayahs: ayahs);
    _pageCache[pageNum] = pd;
    return pd;
  }

  /// Approximate surah/ayah from page number
  (int, int) _pageToSurahAyah(int page) {
    // Simplified mapping — first page of each surah
    // Real app would use a lookup table
    if (page <= 1)  return (1, 1);
    if (page <= 2)  return (1, 1);
    if (page <= 49) return (2, (page - 2) * 5 + 1);
    if (page <= 76) return (3, (page - 49) * 5 + 1);
    return (1, 1);
  }

  Future<List<Map<String, dynamic>>> searchQuran(String query, {int limit = 20}) async {
    final encoded = Uri.encodeComponent(query);
    final d = await _get('/api/v2/quran/search?q=$encoded&limit=$limit');
    return List<Map<String, dynamic>>.from(d['results'] ?? []);
  }

  // ── Recitation ───────────────────────────────────────────────────

  Future<RecitationResultV2> reciteText({
    required int    surah,
    required int    ayah,
    required String text,
    String? sessionId,
  }) async {
    final d = await _post('/api/v2/recitation/text', {
      'surah_number': surah,
      'ayah_number':  ayah,
      'user_text':    text,
      if (sessionId != null) 'session_id': sessionId,
    });
    return RecitationResultV2.fromJson(d);
  }

  Future<Map<String, dynamic>> getHint({
    required int surah,
    required int ayah,
    required int wordPosition,
  }) async {
    return _post('/api/v2/recitation/hint', {
      'surah_number':  surah,
      'ayah_number':   ayah,
      'word_position': wordPosition,
    });
  }

  Future<Map<String, dynamic>> partialCompare({
    required int    surah,
    required int    ayah,
    required String text,
  }) async {
    return _post('/api/v2/recitation/partial', {
      'surah_number': surah,
      'ayah_number':  ayah,
      'user_text':    text,
    });
  }

  Future<Map<String, dynamic>> reciteAudio({
    required int       surah,
    required int       ayah,
    required Uint8List audioBytes,
    String             filename   = 'audio.wav',
    String?            sessionId,
  }) async {
    final uri     = Uri.parse('$baseUrl/api/v2/recitation/audio');
    final request = http.MultipartRequest('POST', uri);
    request.fields['surah_number'] = surah.toString();
    request.fields['ayah_number']  = ayah.toString();
    if (sessionId != null) request.fields['session_id'] = sessionId;
    request.files.add(http.MultipartFile.fromBytes(
      'audio', audioBytes, filename: filename,
    ));
    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) throw ApiException(res.statusCode, res.body);
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  // ── Sessions ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> createSession({
    required int    surah,
    required int    ayahStart,
    required int    ayahEnd,
    String          mode   = 'recitation',
    String          userId = 'demo',
  }) async {
    return _post('/api/v2/session/create', {
      'surah_number': surah,
      'ayah_start':   ayahStart,
      'ayah_end':     ayahEnd,
      'mode':         mode,
      'user_id':      userId,
    });
  }

  Future<Map<String, dynamic>> getSession(String sessionId) async {
    return _get('/api/v2/session/$sessionId');
  }

  // ── Progress ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getProgress(String userId, int surah) async {
    return _get('/api/v2/progress/$userId/$surah');
  }

  Future<Map<String, dynamic>> updateProgress({
    required String userId,
    required int    surah,
    required int    ayah,
    required double accuracy,
  }) async {
    return _post('/api/v2/progress/update', {
      'user_id':      userId,
      'surah_number': surah,
      'ayah_number':  ayah,
      'accuracy':     accuracy,
    });
  }

  Future<Map<String, dynamic>> getMistakes(String userId) async {
    return _get('/api/v2/analytics/mistakes/$userId');
  }

  // ── STT ──────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getSttStatus() async {
    return _get('/api/v2/stt/status');
  }

  // ── Translation ───────────────────────────────────────────────────

  /// Returns English translation for a given surah/ayah.
  /// Tries the backend first; falls back to CDN API.
  Future<String> getAyahTranslation(int surah, int ayah) async {
    // Try our own backend v3 endpoint
    try {
      final d = await _get('/api/v2/quran/translation/$surah/$ayah');
      final t = d['translation'] ?? '';
      if (t.toString().isNotEmpty) return t.toString();
    } catch (_) {}

    // Fallback: jsdelivr CDN (no key needed)
    try {
      final uri = Uri.parse(
          'https://cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1/'
          'editions/en.sahih/$surah/$ayah.json');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return data['text']?.toString() ?? '';
      }
    } catch (_) {}

    return '';
  }

  // ── v3 Hybrid Scoring ────────────────────────────────────────────

  /// Full hybrid compare (text only — no STT needed).
  /// Returns SessionScore dict with text/phoneme/tajweed breakdown.
  Future<Map<String, dynamic>> hybridCompare({
    required int    surah,
    required int    ayah,
    required String userText,
    String?         correctedText,
    String          userId = 'demo',
  }) async {
    return _post('/api/v2/recitation/compare', {
      'surah_number':  surah,
      'ayah_number':   ayah,
      'user_text':     userText,
      if (correctedText != null) 'corrected_text': correctedText,
      'user_id':       userId,
    });
  }

  // ── v3 Phonetic ──────────────────────────────────────────────────

  /// Normalize Arabic text + get phoneme string.
  Future<Map<String, dynamic>> phoneticNormalize(String text) async {
    return _post('/api/v2/phonetic/normalize', {'text': text});
  }

  /// Compare two Arabic words at phoneme level.
  Future<Map<String, dynamic>> phonemeWordCompare(
      String word1, String word2) async {
    return _post('/api/v2/phonetic/word', {'word1': word1, 'word2': word2});
  }

  // ── v3 Tajweed ───────────────────────────────────────────────────

  /// Analyze Tajweed rules in an ayah.
  Future<Map<String, dynamic>> getTajweedAnalysis(int surah, int ayah) async {
    return _get('/api/v2/tajweed/analyze/$surah/$ayah');
  }

  // ── v3 Mistake Memory ────────────────────────────────────────────

  /// Get mistake history + summary for a user.
  Future<Map<String, dynamic>> getMistakeHistory(String userId,
      {int limit = 20}) async {
    return _get('/api/v2/mistakes/$userId?limit=$limit');
  }

  // ── v3 Adaptive Difficulty ───────────────────────────────────────

  /// Record an attempt and get updated difficulty level.
  Future<Map<String, dynamic>> recordDifficulty({
    required String userId,
    required double accuracy,
  }) async {
    return _post('/api/v2/difficulty/record', {
      'user_id':  userId,
      'accuracy': accuracy,
    });
  }

  /// Get current difficulty state for a user.
  Future<Map<String, dynamic>> getDifficulty(String userId) async {
    return _get('/api/v2/difficulty/$userId');
  }

  // ── v3 Voice Comparison ──────────────────────────────────────────

  /// Phoneme-level voice comparison (correct ayah vs user text).
  Future<Map<String, dynamic>> voiceCompare({
    required int    surah,
    required int    ayah,
    required String userText,
    String          userId = 'demo',
  }) async {
    return _post('/api/v2/recitation/phonetic', {
      'surah_number': surah,
      'ayah_number':  ayah,
      'user_text':    userText,
      'user_id':      userId,
    });
  }
}

// ── Singleton ─────────────────────────────────────────────────────────
final apiV2 = ApiServiceV2();

// ── Model helpers for v3 Hybrid results ──────────────────────────────

class HybridWordScore {
  final int     position;
  final String  correctWord;
  final String? saidWord;
  final double  textScore;
  final double  phonemeScore;
  final double  tajweedScore;
  final double  finalScore;
  final String  confidence;
  final String  status;
  final String  errorCategory;
  final String  feedback;
  final List<String> tajweedRules;

  const HybridWordScore({
    required this.position,
    required this.correctWord,
    this.saidWord,
    required this.textScore,
    required this.phonemeScore,
    required this.tajweedScore,
    required this.finalScore,
    required this.confidence,
    required this.status,
    required this.errorCategory,
    required this.feedback,
    required this.tajweedRules,
  });

  factory HybridWordScore.fromJson(Map<String, dynamic> j) => HybridWordScore(
    position:      j['position']       ?? 0,
    correctWord:   j['correct_word']   ?? '',
    saidWord:      j['said_word'],
    textScore:     (j['text_score']    ?? 0).toDouble(),
    phonemeScore:  (j['phoneme_score'] ?? 0).toDouble(),
    tajweedScore:  (j['tajweed_score'] ?? 0).toDouble(),
    finalScore:    (j['final_score']   ?? 0).toDouble(),
    confidence:    j['confidence']     ?? 'low',
    status:        j['status']         ?? 'missing',
    errorCategory: j['error_category'] ?? 'missing',
    feedback:      j['feedback']       ?? '',
    tajweedRules:  List<String>.from(j['tajweed_rules'] ?? []),
  );

  /// Map status to color index for Flutter UI
  /// 0=correct, 1=almost, 2=wrong, 3=missing
  int get colorIndex {
    switch (status) {
      case 'correct':       return 0;
      case 'almost_correct': return 1;
      case 'wrong':         return 2;
      case 'missing':       return 3;
      default:              return 2;
    }
  }
}

class HybridSessionScore {
  final double   finalScore;
  final double   textAcc;
  final double   phonemeAcc;
  final double   tajweedAcc;
  final String   confidence;
  final double   wordAccuracy;
  final int      correctCount;
  final int      almostCount;
  final int      wrongCount;
  final int      missingCount;
  final int      totalWords;
  final String   nextHint;
  final String   overallError;
  final String   feedbackMessage;
  final Map<String, int> tajweedSummary;
  final List<HybridWordScore> words;

  const HybridSessionScore({
    required this.finalScore,
    required this.textAcc,
    required this.phonemeAcc,
    required this.tajweedAcc,
    required this.confidence,
    required this.wordAccuracy,
    required this.correctCount,
    required this.almostCount,
    required this.wrongCount,
    required this.missingCount,
    required this.totalWords,
    required this.nextHint,
    required this.overallError,
    required this.feedbackMessage,
    required this.tajweedSummary,
    required this.words,
  });

  factory HybridSessionScore.fromJson(Map<String, dynamic> j) =>
      HybridSessionScore(
    finalScore:     (j['final_score']    ?? 0).toDouble(),
    textAcc:        (j['text_acc']       ?? 0).toDouble(),
    phonemeAcc:     (j['phoneme_acc']    ?? 0).toDouble(),
    tajweedAcc:     (j['tajweed_acc']    ?? 0).toDouble(),
    confidence:     j['confidence']      ?? 'low',
    wordAccuracy:   (j['word_accuracy']  ?? 0).toDouble(),
    correctCount:   j['correct_count']   ?? 0,
    almostCount:    j['almost_count']    ?? 0,
    wrongCount:     j['wrong_count']     ?? 0,
    missingCount:   j['missing_count']   ?? 0,
    totalWords:     j['total_words']     ?? 0,
    nextHint:       j['next_hint']       ?? '',
    overallError:   j['overall_error']   ?? 'none',
    feedbackMessage: j['feedback_message'] ?? '',
    tajweedSummary: Map<String, int>.from(
        (j['tajweed_summary'] as Map? ?? {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toInt()))),
    words: (j['words'] as List? ?? [])
        .map((w) => HybridWordScore.fromJson(w as Map<String, dynamic>))
        .toList(),
  );

  String get confidenceLabel {
    switch (confidence) {
      case 'perfect': return 'مثالي';
      case 'high':    return 'عالي';
      case 'medium':  return 'متوسط';
      case 'low':     return 'منخفض';
      default:        return 'منخفض جداً';
    }
  }
}
