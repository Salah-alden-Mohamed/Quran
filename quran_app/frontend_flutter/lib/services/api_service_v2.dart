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
  /// Tries the backend first; falls back to Quran.com API.
  Future<String> getAyahTranslation(int surah, int ayah) async {
    // Try our own backend first
    try {
      final d = await _get('/api/v2/quran/ayah/$surah/$ayah/translation');
      final t = d['translation'] ?? d['text'] ?? '';
      if (t.toString().isNotEmpty) return t.toString();
    } catch (_) {}

    // Fallback: Quran.com public API (no key needed)
    try {
      final uri = Uri.parse(
          'https://api.qurancdn.com/api/qdc/verses/by_key/$surah:$ayah'
          '?translations=131&fields=text_uthmani');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final verses = data['verse'] as Map<String, dynamic>?;
        final translations = verses?['translations'] as List?;
        if (translations != null && translations.isNotEmpty) {
          return translations[0]['text']?.toString() ?? '';
        }
      }
    } catch (_) {}

    throw Exception('Translation unavailable');
  }
}

// ── Singleton ─────────────────────────────────────────────────────────
final apiV2 = ApiServiceV2();
