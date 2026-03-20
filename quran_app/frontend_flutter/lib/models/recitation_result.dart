// ============================================================
// RECITATION RESULT MODEL
// ============================================================

class RecitationResult {
  final int surahNumber;
  final int ayahNumber;
  final String ayahText;
  final String userText;
  final List<WordResult> words;
  final List<int> correct;
  final List<Map<String, dynamic>> wrong;
  final List<int> missing;
  final List<String> extra;
  final double accuracyScore;
  final double wordAccuracy;
  final String nextHint;
  final String feedbackMessage;
  final int totalWords;
  final int correctCount;
  final int wrongCount;
  final int missingCount;
  final int? processingMs;
  final String? sessionId;

  const RecitationResult({
    required this.surahNumber,
    required this.ayahNumber,
    required this.ayahText,
    required this.userText,
    required this.words,
    required this.correct,
    required this.wrong,
    required this.missing,
    required this.extra,
    required this.accuracyScore,
    required this.wordAccuracy,
    required this.nextHint,
    required this.feedbackMessage,
    required this.totalWords,
    required this.correctCount,
    required this.wrongCount,
    required this.missingCount,
    this.processingMs,
    this.sessionId,
  });

  factory RecitationResult.fromJson(Map<String, dynamic> j) {
    return RecitationResult(
      surahNumber: j['surah_number'] ?? 0,
      ayahNumber: j['ayah_number'] ?? 0,
      ayahText: j['ayah_text'] ?? '',
      userText: j['user_text'] ?? '',
      words: (j['words'] as List? ?? []).map((w) => WordResult.fromJson(w)).toList(),
      correct: List<int>.from(j['correct'] ?? []),
      wrong: List<Map<String, dynamic>>.from(j['wrong'] ?? []),
      missing: List<int>.from(j['missing'] ?? []),
      extra: List<String>.from(j['extra'] ?? []),
      accuracyScore: (j['accuracy_score'] ?? 0.0).toDouble(),
      wordAccuracy: (j['word_accuracy'] ?? 0.0).toDouble(),
      nextHint: j['next_hint'] ?? '',
      feedbackMessage: j['feedback_message'] ?? '',
      totalWords: j['total_words'] ?? 0,
      correctCount: j['correct_count'] ?? 0,
      wrongCount: j['wrong_count'] ?? 0,
      missingCount: j['missing_count'] ?? 0,
      processingMs: j['processing_ms'],
      sessionId: j['session_id'],
    );
  }
}

class WordResult {
  final int position;
  final String correctWord;
  final String? saidWord;
  final String status; // correct | wrong | missing | extra
  final double similarity;

  const WordResult({
    required this.position,
    required this.correctWord,
    this.saidWord,
    required this.status,
    required this.similarity,
  });

  factory WordResult.fromJson(Map<String, dynamic> j) {
    return WordResult(
      position: j['position'] ?? 0,
      correctWord: j['correct_word'] ?? '',
      saidWord: j['said_word'],
      status: j['status'] ?? 'missing',
      similarity: (j['similarity'] ?? 0.0).toDouble(),
    );
  }
}
