"""
=================================================================
PHONETIC NORMALIZATION ENGINE  —  phonetic_normalizer.py
=================================================================
Converts Uthmani / user-typed Arabic text into three forms:
  original   → untouched input
  normalized → letter-unified, diacritic-free form used for
               string comparison (same as ArabicNormalizerV2)
  phonetic   → ASCII-style transcription suitable for
               phoneme-level edit-distance scoring

Special dictionary handles common Quran variant spellings.

Output
------
{
  "original":   "ٱلصَّلَوٰةَ",
  "normalized": "الصلاه",
  "phonetic":   "AlSlwh"
}

Usage
-----
from core.phonetic_normalizer import phonetic_normalizer, normalize_word

result = phonetic_normalizer.process("ٱلصَّلَوٰةَ")
# → {"original": "ٱلصَّلَوٰةَ", "normalized": "الصلاه", "phonetic": "AlSlwh"}
"""

import re
import json
from typing import Dict, List, Optional, Tuple


# ─────────────────────────────────────────────────────────────────────
# SPECIAL DICTIONARY
# Maps common Uthmani / variant spellings → normalized canonical form
# KEY: normalized form (no tashkeel), VALUE: canonical normalized form
# ─────────────────────────────────────────────────────────────────────
SPECIAL_DICT: Dict[str, str] = {
    # Surah / ayah level
    "الصلوه":       "الصلاة",
    "الصلاه":       "الصلاة",
    "الزكوه":       "الزكاة",
    "الزكاه":       "الزكاة",
    "الحيوه":       "الحياة",
    "الحياه":       "الحياة",
    "الصلوة":       "الصلاة",
    "الزكوة":       "الزكاة",
    "هاذا":         "هذا",
    "هذه":          "هذه",
    "هاؤلاء":       "هؤلاء",
    "الرحمان":      "الرحمن",
    "الرحمان":      "الرحمن",
    "اسرائيل":      "إسرائيل",
    "اسماعيل":      "إسماعيل",
    "ابراهيم":      "إبراهيم",
    "اسحاق":        "إسحاق",
    "الانسان":      "الإنسان",
    "الارض":        "الأرض",
    "السماوات":     "السماوات",
    "الاخره":       "الآخرة",
    "الاخرة":       "الآخرة",
    "الاخرة":       "الآخرة",
    "الاخره":       "الآخرة",
    "المسيح":       "المسيح",
    "النبيين":      "النبيين",
    "الملائكه":     "الملائكة",
    "الملائكة":     "الملائكة",
    "رحمه":         "رحمة",
    "نعمه":         "نعمة",
    "جنه":          "جنة",
    "سنه":          "سنة",
    # Special Uthmani spellings from Hafs recitation
    "ٱلصَّلَوٰةَ":  "الصلاة",
    "هَٰذَا":       "هذا",
    "هَٰذِهِ":      "هذه",
    "ٰذَٰلِكَ":     "ذلك",
    "ذَٰلِكَ":      "ذلك",
    "لَٰكِن":       "لكن",
    "لَٰكِنَّ":     "لكن",
    "ٱلرَّحۡمَٰنِ": "الرحمن",
    "ٱلْقُرْءَانَ": "القرآن",
    "ٱلْقُرْآنَ":   "القرآن",
    "وَٰلِدَيۡنِ":  "والدين",
    "ٱلصَّٰبِرِينَ":"الصابرين",
    # Common Whisper confusions
    "العلمين":      "العالمين",
    "نستعن":        "نستعين",
    "ملك":          "مالك",
    "احد":          "أحد",
}


# ─────────────────────────────────────────────────────────────────────
# PHONEME TABLE  (Arabic letter → ASCII phoneme tag)
# Convention: uppercase = emphatic / pharyngeal / uvular
# ─────────────────────────────────────────────────────────────────────
LETTER_TO_PHONEME: Dict[str, str] = {
    "ا": "A",   # alef bare
    "ب": "b",   # ba
    "ت": "t",   # ta
    "ث": "th",  # tha
    "ج": "j",   # jeem
    "ح": "H",   # ha (pharyngeal)
    "خ": "kh",  # kha
    "د": "d",   # dal
    "ذ": "dh",  # dhal
    "ر": "r",   # ra
    "ز": "z",   # zay
    "س": "s",   # seen
    "ش": "sh",  # sheen
    "ص": "S",   # sad (emphatic)
    "ض": "D",   # dad (emphatic)
    "ط": "T",   # ta (emphatic)
    "ظ": "Z",   # dha (emphatic)
    "ع": "a'",  # ayn
    "غ": "gh",  # ghayn
    "ف": "f",   # fa
    "ق": "q",   # qaf
    "ك": "k",   # kaf
    "ل": "l",   # lam
    "م": "m",   # meem
    "ن": "n",   # nun
    "ه": "h",   # ha
    "و": "w",   # waw
    "ي": "y",   # ya
    "ء": "'",   # hamza
    "ة": "h",   # ta marbuta → h sound at pause
    "ى": "aa",  # alef maqsura
    "آ": "AA",  # alef madda
    "أ": "A",   # alef + hamza above
    "إ": "i",   # alef + hamza below
    "ئ": "y'",  # ya + hamza
    "ؤ": "w'",  # waw + hamza
    "ٱ": "A",   # alef wasla
    "لا": "lA", # lam-alef ligature (special)
}


# ─────────────────────────────────────────────────────────────────────
# REGEX HELPERS
# ─────────────────────────────────────────────────────────────────────
_TASHKEEL = re.compile(
    r"[\u0610-\u061A\u064B-\u065F\u0670"
    r"\u06D6-\u06DC\u06DF-\u06E4\u06E7\u06E8\u06EA-\u06ED]"
)
_TATWEEL  = re.compile(r"\u0640")

_ALEF_MAP = str.maketrans({
    "\u0622": "\u0627",  # آ → ا
    "\u0623": "\u0627",  # أ → ا
    "\u0625": "\u0627",  # إ → ا
    "\u0671": "\u0627",  # ٱ → ا
    "\u0673": "\u0627",  # ٳ → ا
    "\u0675": "\u0627",  # ٵ → ا
})

_MISC_MAP = str.maketrans({
    "\u0629": "\u0647",  # ة → ه
    "\u0649": "\u064A",  # ى → ي
    "\u06CC": "\u064A",  # ی → ي
})


# ─────────────────────────────────────────────────────────────────────
# PHONETIC NORMALIZER CLASS
# ─────────────────────────────────────────────────────────────────────

class PhoneticNormalizer:
    """
    Full phonetic normalization pipeline for Arabic Quran text.

    Three outputs per input string:
      original   : raw input (unchanged)
      normalized : diacritic-free, letter-unified form
      phonetic   : ASCII phoneme sequence for distance scoring

    Special dictionary is consulted BEFORE normalization so that
    Uthmani variant spellings are canonicalized first.
    """

    def __init__(self, special_dict: Optional[Dict[str, str]] = None):
        self._special = special_dict if special_dict is not None else SPECIAL_DICT

    # ── low-level normalize ──────────────────────────────────────────

    def _strip_tashkeel(self, text: str) -> str:
        text = _TASHKEEL.sub("", text)
        text = _TATWEEL.sub("", text)
        return text

    def _unify_letters(self, text: str) -> str:
        text = text.translate(_ALEF_MAP)
        text = text.translate(_MISC_MAP)
        return text

    def normalize_raw(self, text: str) -> str:
        """
        Produce normalized form:
          - remove tashkeel / tatweel
          - unify alef variants → ا
          - ة → ه,  ى / ی → ي
          - strip non-Arabic characters
          - collapse whitespace
        Does NOT apply special dictionary.
        """
        t = self._strip_tashkeel(text)
        t = self._unify_letters(t)
        t = re.sub(r"[^\u0600-\u06FF\s]", "", t)
        return " ".join(t.split()).strip()

    # ── special-dict lookup ──────────────────────────────────────────

    def _apply_special_dict(self, text: str) -> str:
        """
        Word-by-word replacement using special dictionary.
        Tries raw word first, then normalized form.
        """
        words = text.split()
        out   = []
        for w in words:
            # Try as-is
            if w in self._special:
                out.append(self._special[w])
                continue
            # Try normalized
            w_norm = self.normalize_raw(w)
            if w_norm in self._special:
                out.append(self._special[w_norm])
                continue
            out.append(w)
        return " ".join(out)

    # ── phoneme conversion ───────────────────────────────────────────

    def to_phonemes(self, normalized_text: str) -> str:
        """
        Convert normalized Arabic text (no tashkeel, unified letters)
        to ASCII phoneme string.

        Each Arabic character is mapped via LETTER_TO_PHONEME.
        Unknown characters are skipped.
        Words are separated by a single space.
        """
        result_words = []
        for word in normalized_text.split():
            phonemes = []
            i = 0
            while i < len(word):
                # Try two-char combo first (لا)
                two = word[i:i+2]
                if two in LETTER_TO_PHONEME:
                    phonemes.append(LETTER_TO_PHONEME[two])
                    i += 2
                elif word[i] in LETTER_TO_PHONEME:
                    phonemes.append(LETTER_TO_PHONEME[word[i]])
                    i += 1
                else:
                    i += 1  # skip unknown
            result_words.append("".join(phonemes))
        return " ".join(result_words)

    # ── full pipeline ────────────────────────────────────────────────

    def process(self, text: str) -> Dict[str, str]:
        """
        Full normalization pipeline.

        Returns
        -------
        {
          "original":   <unchanged input>,
          "normalized": <diacritic-free, letter-unified>,
          "phonetic":   <ASCII phoneme sequence>
        }
        """
        original   = text
        # Step 1: special dictionary
        after_dict = self._apply_special_dict(text)
        # Step 2: normalize
        normalized = self.normalize_raw(after_dict)
        # Step 3: phoneme string
        phonetic   = self.to_phonemes(normalized)

        return {
            "original":   original,
            "normalized": normalized,
            "phonetic":   phonetic,
        }

    def process_word(self, word: str) -> Dict[str, str]:
        """Single-word version of process()."""
        return self.process(word)

    def normalize(self, text: str) -> str:
        """Shorthand: return only normalized form."""
        return self.process(text)["normalized"]

    def phonetic(self, text: str) -> str:
        """Shorthand: return only phonetic form."""
        return self.process(text)["phonetic"]

    def tokenize(self, text: str) -> List[str]:
        """Tokenize into normalized words."""
        return self.normalize(text).split()

    # ── batch ────────────────────────────────────────────────────────

    def process_batch(self, texts: List[str]) -> List[Dict[str, str]]:
        return [self.process(t) for t in texts]

    def process_words(self, words: List[str]) -> List[Dict[str, str]]:
        return [self.process_word(w) for w in words]


# ── singleton ─────────────────────────────────────────────────────────
phonetic_normalizer = PhoneticNormalizer()


# ── convenience aliases ───────────────────────────────────────────────
def normalize_word(word: str) -> str:
    return phonetic_normalizer.normalize(word)

def phoneme_word(word: str) -> str:
    return phonetic_normalizer.phonetic(word)

def process_text(text: str) -> Dict[str, str]:
    return phonetic_normalizer.process(text)


# ─────────────────────────────────────────────────────────────────────
# QUICK DEMO
# ─────────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    samples = [
        "ٱلصَّلَوٰةَ",
        "هَٰذَا",
        "بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ",
        "الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ",
        "إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ",
        "الرحمان",   # ← special dict
        "العلمين",   # ← special dict
    ]

    pn = PhoneticNormalizer()
    print("PhoneticNormalizer Demo\n" + "="*60)
    for s in samples:
        r = pn.process(s)
        print(f"  IN  : {r['original']}")
        print(f"  NORM: {r['normalized']}")
        print(f"  PHON: {r['phonetic']}")
        print()
