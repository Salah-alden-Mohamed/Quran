// ═══════════════════════════════════════════════════════════════════
// PHONETIC NORMALIZER — Flutter/Dart client-side module
// ═══════════════════════════════════════════════════════════════════
// Client-side Arabic normalization that mirrors the Python backend.
// Used for quick local normalization before sending to API.
//
// Output: PhoneticResult { original, normalized, phonetic }
//
// Usage:
//   final result = phoneticNormalizer.process("بِسْمِ اللَّهِ");
//   print(result.normalized); // "بسم الله"
//   print(result.phonetic);   // "bsm Allh"
// ═══════════════════════════════════════════════════════════════════

// ignore_for_file: non_constant_identifier_names

// ─────────────────────────────────────────────────────────────────────
// MODEL
// ─────────────────────────────────────────────────────────────────────

class PhoneticResult {
  final String original;
  final String normalized;
  final String phonetic;

  const PhoneticResult({
    required this.original,
    required this.normalized,
    required this.phonetic,
  });

  Map<String, String> toJson() => {
    'original':   original,
    'normalized': normalized,
    'phonetic':   phonetic,
  };

  @override
  String toString() =>
      'PhoneticResult(norm: $normalized, phon: $phonetic)';
}


// ─────────────────────────────────────────────────────────────────────
// SPECIAL DICTIONARY  (Uthmani variant → canonical normalized form)
// ─────────────────────────────────────────────────────────────────────
const Map<String, String> _kSpecialDict = {
  'الصلوه':   'الصلاة',
  'الصلاه':   'الصلاة',
  'الزكوه':   'الزكاة',
  'الزكاه':   'الزكاة',
  'الحيوه':   'الحياة',
  'الحياه':   'الحياة',
  'هاذا':     'هذا',
  'الرحمان':  'الرحمن',
  'العلمين':  'العالمين',
  'نستعن':    'نستعين',
  'ملك':      'مالك',
  'احد':      'أحد',
  'اليهم':    'إليهم',
  'اله':      'إله',
  'رحمه':     'رحمة',
  'نعمه':     'نعمة',
  'جنه':      'جنة',
};


// ─────────────────────────────────────────────────────────────────────
// PHONEME TABLE  (Arabic letter → ASCII tag)
// ─────────────────────────────────────────────────────────────────────
const Map<String, String> _kPhonemeTable = {
  'ا': 'A',  'آ': 'A',  'أ': 'A',  'إ': 'i',  'ٱ': 'A',
  'ب': 'b',  'ت': 't',  'ث': 'C',  'ج': 'j',  'ح': 'H',
  'خ': 'x',  'د': 'd',  'ذ': 'v',  'ر': 'r',  'ز': 'z',
  'س': 's',  'ش': 'G',  'ص': 'S',  'ض': 'D',  'ط': 'T',
  'ظ': 'V',  'ع': 'E',  'غ': 'g',  'ف': 'f',  'ق': 'q',
  'ك': 'k',  'ل': 'l',  'م': 'm',  'ن': 'n',  'ه': 'h',
  'و': 'w',  'ي': 'y',  'ء': 'P',  'ئ': 'y',  'ؤ': 'w',
  'ة': 'h',  'ى': 'a',
};

// Tashkeel Unicode ranges to remove
const String _kTashkeelPattern =
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06DC\u06DF-\u06E4\u06E7\u06E8\u06EA-\u06ED]';

// Alef variants → bare alef ا
const Map<String, String> _kAlefMap = {
  '\u0622': '\u0627',   // آ → ا
  '\u0623': '\u0627',   // أ → ا
  '\u0625': '\u0627',   // إ → ا
  '\u0671': '\u0627',   // ٱ → ا
  '\u0673': '\u0627',   // ٳ → ا
  '\u0675': '\u0627',   // ٵ → ا
};

// Misc letter normalizations
const Map<String, String> _kMiscMap = {
  '\u0629': '\u0647',   // ة → ه
  '\u0649': '\u064A',   // ى → ي
  '\u06CC': '\u064A',   // ی → ي
};


// ─────────────────────────────────────────────────────────────────────
// PHONETIC NORMALIZER CLASS
// ─────────────────────────────────────────────────────────────────────

class PhoneticNormalizer {
  const PhoneticNormalizer();

  // ── strip tashkeel ──────────────────────────────────────────────

  String _stripTashkeel(String text) {
    return text.replaceAll(
      RegExp(_kTashkeelPattern),
      '',
    ).replaceAll('\u0640', '');   // tatweel
  }

  // ── unify letters ───────────────────────────────────────────────

  String _unifyLetters(String text) {
    for (final entry in _kAlefMap.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    for (final entry in _kMiscMap.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    return text;
  }

  // ── remove non-Arabic ───────────────────────────────────────────

  String _removeNonArabic(String text) {
    return text
        .replaceAll(RegExp(r'[^\u0600-\u06FF\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // ── raw normalize (no special dict) ─────────────────────────────

  String normalizeRaw(String text) {
    if (text.isEmpty) return '';
    String t = _stripTashkeel(text);
    t = _unifyLetters(t);
    t = _removeNonArabic(t);
    return t;
  }

  // ── apply special dict ──────────────────────────────────────────

  String _applyDict(String text) {
    final words = text.split(' ');
    return words.map((w) {
      if (_kSpecialDict.containsKey(w)) return _kSpecialDict[w]!;
      final norm = normalizeRaw(w);
      if (_kSpecialDict.containsKey(norm)) return _kSpecialDict[norm]!;
      return w;
    }).join(' ');
  }

  // ── to phonemes ─────────────────────────────────────────────────

  String toPhonemes(String normalizedText) {
    final result = StringBuffer();
    bool firstWord = true;
    for (final word in normalizedText.split(' ')) {
      if (word.isEmpty) continue;
      if (!firstWord) result.write(' ');
      firstWord = false;
      for (final ch in word.split('')) {
        final p = _kPhonemeTable[ch];
        if (p != null) result.write(p);
      }
    }
    return result.toString();
  }

  // ── full pipeline ────────────────────────────────────────────────

  PhoneticResult process(String text) {
    if (text.isEmpty) {
      return const PhoneticResult(
          original: '', normalized: '', phonetic: '');
    }
    final afterDict = _applyDict(text);
    final normalized = normalizeRaw(afterDict);
    final phonetic   = toPhonemes(normalized);
    return PhoneticResult(
        original: text, normalized: normalized, phonetic: phonetic);
  }

  String normalize(String text)  => process(text).normalized;
  String phonetic(String text)   => process(text).phonetic;
  List<String> tokenize(String text) =>
      normalize(text).split(' ').where((w) => w.isNotEmpty).toList();
}


// ── Singleton ─────────────────────────────────────────────────────────
const phoneticNormalizer = PhoneticNormalizer();
