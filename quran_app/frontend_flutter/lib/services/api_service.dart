// ═══════════════════════════════════════════════════════════════════
// API SERVICE v1 — Legacy HTTP client (kept for compatibility)
// All new code should use api_service_v2.dart
// ═══════════════════════════════════════════════════════════════════
// NOTE: This file uses inline model definitions to avoid missing
// model file imports. The v2 service (api_service_v2.dart) is the
// primary service used by all current screens.
// ═══════════════════════════════════════════════════════════════════

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/recitation_result.dart';

// ─────────────────────────────────────────────────────────────────────
// INLINE MODELS (legacy — v1 API shapes)
// ─────────────────────────────────────────────────────────────────────

class SurahModel {
  final int    number;
  final String name;
  final String englishName;
  final int    numberOfAyahs;
  final String revelationType;

  const SurahModel({
    required this.number,
    required this.name,
    required this.englishName,
    required this.numberOfAyahs,
    required this.revelationType,
  });

  factory SurahModel.fromJson(Map<String, dynamic> j) => SurahModel(
    number:          j['number']         ?? 0,
    name:            j['name']           ?? '',
    englishName:     j['englishName']    ?? '',
    numberOfAyahs:   j['numberOfAyahs'] ?? 0,
    revelationType:  j['revelationType'] ?? 'meccan',
  );
}

class AyahModel {
  final int    surah;
  final int    ayah;
  final String text;
  final List<String> words;

  const AyahModel({
    required this.surah,
    required this.ayah,
    required this.text,
    required this.words,
  });

  factory AyahModel.fromJson(Map<String, dynamic> j) => AyahModel(
    surah: j['surah'] ?? 0,
    ayah:  j['ayah']  ?? 0,
    text:  j['text']  ?? '',
    words: List<String>.from(j['words'] ?? []),
  );
}

// ─────────────────────────────────────────────────────────────────────
// SERVICE
// ─────────────────────────────────────────────────────────────────────
class ApiService {
  static const String _baseUrl = 'http://localhost:8000';
  static const Duration _timeout = Duration(seconds: 30);

  final http.Client _client = http.Client();

  // ── QURAN DATA ─────────────────────────────────────────────────

  Future<List<SurahModel>> getSurahList() async {
    final resp = await _client
        .get(Uri.parse('$_baseUrl/api/v1/quran/surahs'))
        .timeout(_timeout);
    _assertOk(resp);
    final data = jsonDecode(resp.body);
    return (data['data'] as List)
        .map((s) => SurahModel.fromJson(s as Map<String, dynamic>))
        .toList();
  }

  Future<SurahModel> getSurah(int surahNumber) async {
    final resp = await _client
        .get(Uri.parse('$_baseUrl/api/v1/quran/surah/$surahNumber'))
        .timeout(_timeout);
    _assertOk(resp);
    return SurahModel.fromJson(
        jsonDecode(resp.body)['data'] as Map<String, dynamic>);
  }

  Future<AyahModel> getAyah(int surahNumber, int ayahNumber) async {
    final resp = await _client
        .get(Uri.parse(
            '$_baseUrl/api/v1/quran/ayah/$surahNumber/$ayahNumber'))
        .timeout(_timeout);
    _assertOk(resp);
    return AyahModel.fromJson(
        jsonDecode(resp.body)['data'] as Map<String, dynamic>);
  }

  // ── RECITATION ─────────────────────────────────────────────────

  Future<RecitationResult> submitTextRecitation({
    required int    surahNumber,
    required int    ayahNumber,
    required String userText,
    String?         sessionId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_baseUrl/api/v1/recitation/text'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'surah_number': surahNumber,
            'ayah_number':  ayahNumber,
            'user_text':    userText,
            if (sessionId != null) 'session_id': sessionId,
          }),
        )
        .timeout(_timeout);
    _assertOk(resp);
    return RecitationResult.fromJson(
        jsonDecode(resp.body)['data'] as Map<String, dynamic>);
  }

  // ── HEALTH ─────────────────────────────────────────────────────

  Future<bool> checkHealth() async {
    try {
      final resp = await _client
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(const Duration(seconds: 5));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ── HELPERS ────────────────────────────────────────────────────

  void _assertOk(http.Response resp) {
    if (resp.statusCode != 200) {
      throw ApiException(resp.statusCode, resp.body);
    }
  }

  void dispose() => _client.close();
}

class ApiException implements Exception {
  final int    statusCode;
  final String body;
  ApiException(this.statusCode, this.body);

  @override
  String toString() => 'ApiException: $statusCode — $body';
}
