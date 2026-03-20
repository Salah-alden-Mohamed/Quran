"""
=================================================================
PHONEME MAPPER & LEVENSHTEIN COMPARISON  —  phoneme_mapper.py
=================================================================
Converts Arabic words to canonical phoneme sequences and computes
edit-distance–based similarity at the phoneme level.

Phoneme Groups (for soft matching):
  Sibilants  : س ص ث   →  group S
  Dentals    : ت ط      →  group T
  Pharyngeal : ح ه      →  group H
  Glottal    : ع ء أ    →  group A
  Velars     : ق ك      →  group K
  Voiced-D   : د ض      →  group D
  Z-group    : ذ ز ظ    →  group Z
  Labials    : ف ب      →  group B  (rare swap)

Usage
-----
from core.phoneme_mapper import phoneme_mapper

# Single word
r = phoneme_mapper.compare_words("قال", "كال")
# → {"word1":"قال","phoneme1":"qAl","word2":"كال","phoneme2":"kAl",
#    "text_match": False, "lev_score":0.67, "phoneme_score":0.89,
#    "final_score":0.89, "layer":"phonetic"}

# Two Arabic strings
score = phoneme_mapper.sentence_similarity("الحمد لله", "الحمد الله")
"""

import re
from typing import Dict, List, Tuple, Optional

try:
    import Levenshtein as _lev_lib
    def _lev_dist(a: str, b: str) -> int:
        return _lev_lib.distance(a, b)
except ImportError:
    def _lev_dist(a: str, b: str) -> int:   # pure-python fallback
        n, m = len(a), len(b)
        dp = list(range(m + 1))
        for i in range(1, n + 1):
            prev, dp[0] = dp[0], i
            for j in range(1, m + 1):
                temp = dp[j]
                dp[j] = prev if a[i-1] == b[j-1] else 1 + min(prev, dp[j], dp[j-1])
                prev = temp
        return dp[m]


# ─────────────────────────────────────────────────────────────────────
# PHONEME TABLE  (Arabic letter / digraph → single-char phoneme token)
# We use single ASCII chars as tokens so Levenshtein works char-by-char.
# ─────────────────────────────────────────────────────────────────────
#
# Convention:
#   UPPERCASE = emphatic / pharyngeal / uvular
#   lowercase = normal articulation
#   digits    = multi-sound digraphs encoded as unique token
#
PHONEME_TABLE: Dict[str, str] = {
    # ── alef family ─────────────────────────────────
    "ا":  "A",   # bare alef
    "آ":  "A",   # alef madda  → same token (long A)
    "أ":  "A",   # alef + hamza above
    "إ":  "i",   # alef + hamza below  → i-onset
    "ٱ":  "A",   # alef wasla
    "ى":  "a",   # alef maqsura  → a-ending
    # ── ba family ───────────────────────────────────
    "ب":  "b",
    "ف":  "f",
    # ── ta family ───────────────────────────────────
    "ت":  "t",
    "ط":  "T",   # emphatic T
    "ث":  "C",   # tha → token C (unique)
    # ── jeem / ha / kha ─────────────────────────────
    "ج":  "j",
    "ح":  "H",   # pharyngeal H
    "خ":  "x",   # kha → x token
    # ── dal / dhal ──────────────────────────────────
    "د":  "d",
    "ذ":  "v",   # dhal → v token (unique)
    "ض":  "D",   # emphatic D
    "ظ":  "V",   # emphatic dhal
    # ── ra / zay ────────────────────────────────────
    "ر":  "r",
    "ز":  "z",
    # ── seen / sheen / sad ──────────────────────────
    "س":  "s",
    "ش":  "G",   # sheen → G token (unique)
    "ص":  "S",   # emphatic S
    # ── ayn / ghayn ─────────────────────────────────
    "ع":  "E",   # ayn → E token
    "غ":  "g",   # ghayn
    # ── fa / qaf / kaf ──────────────────────────────
    "ق":  "q",
    "ك":  "k",
    # ── lam / meem / nun ────────────────────────────
    "ل":  "l",
    "م":  "m",
    "ن":  "n",
    # ── ha / waw / ya ────────────────────────────────
    "ه":  "h",
    "و":  "w",
    "ي":  "y",
    # ── hamza forms ─────────────────────────────────
    "ء":  "P",   # isolated hamza → P token
    "ئ":  "y",   # ya + hamza → y
    "ؤ":  "w",   # waw + hamza → w
    # ── special ─────────────────────────────────────
    "ة":  "h",   # ta marbuta → h at pause
    "ی":  "y",   # Farsi ya → y
}

# Soft-match groups: letters that share the same token get distance=0.
# Plus we define explicit "near" pairs for partial credit.
NEAR_PAIRS: List[Tuple[str, str]] = [
    # sibilants
    ("s", "S"),  # س ↔ ص
    ("s", "C"),  # س ↔ ث
    ("S", "C"),  # ص ↔ ث
    # dentals
    ("t", "T"),  # ت ↔ ط
    # voiced-D
    ("d", "D"),  # د ↔ ض
    # Z-group
    ("v", "z"),  # ذ ↔ ز
    ("v", "V"),  # ذ ↔ ظ
    ("z", "V"),  # ز ↔ ظ
    # pharyngeal / glottal
    ("H", "h"),  # ح ↔ ه
    ("E", "A"),  # ع ↔ ا (ayn drop)
    ("E", "P"),  # ع ↔ ء
    ("A", "P"),  # ا ↔ ء
    # velars
    ("q", "k"),  # ق ↔ ك
    # ghayn / kha
    ("g", "x"),  # غ ↔ خ
]

# Build lookup set for O(1) checking
NEAR_SET = frozenset((a, b) for a, b in NEAR_PAIRS) | \
           frozenset((b, a) for a, b in NEAR_PAIRS)

# Normalisation helper (same as PhoneticNormalizer)
_TASHKEEL = re.compile(
    r"[\u0610-\u061A\u064B-\u065F\u0670"
    r"\u06D6-\u06DC\u06DF-\u06E4\u06E7\u06E8\u06EA-\u06ED]"
)
_TATWEEL  = re.compile(r"\u0640")
_ALEF_MAP = str.maketrans({
    "\u0622": "\u0627", "\u0623": "\u0627",
    "\u0625": "\u0627", "\u0671": "\u0627",
    "\u0673": "\u0627", "\u0675": "\u0627",
})
_MISC_MAP = str.maketrans({
    "\u0629": "\u0647",   # ة → ه
    "\u0649": "\u064A",   # ى → ي
    "\u06CC": "\u064A",   # ی → ي
})


def _arabic_normalize(text: str) -> str:
    """Minimal normalize: remove tashkeel + unify letters."""
    t = _TASHKEEL.sub("", text)
    t = _TATWEEL.sub("", t)
    t = t.translate(_ALEF_MAP)
    t = t.translate(_MISC_MAP)
    t = re.sub(r"[^\u0600-\u06FF\s]", "", t)
    return " ".join(t.split()).strip()


# ─────────────────────────────────────────────────────────────────────
# CORE PHONEME MAPPER CLASS
# ─────────────────────────────────────────────────────────────────────

class PhonemeMapper:
    """
    Maps normalized Arabic words to phoneme token strings,
    then computes Levenshtein similarity with soft-match support.
    """

    # ── conversion ───────────────────────────────────────────────────

    def word_to_phonemes(self, word: str) -> str:
        """
        Convert a single Arabic word (normalized, no tashkeel) to
        a phoneme token string.

        Example: "قال" → "qAl"
        """
        norm = _arabic_normalize(word)
        out  = []
        for ch in norm:
            if ch in PHONEME_TABLE:
                out.append(PHONEME_TABLE[ch])
            elif ch == " ":
                out.append(" ")
            # else: skip (non-Arabic)
        return "".join(out)

    def text_to_phonemes(self, text: str) -> str:
        """
        Convert full Arabic text to space-separated phoneme string.
        """
        norm  = _arabic_normalize(text)
        parts = []
        for word in norm.split():
            parts.append(self.word_to_phonemes(word))
        return " ".join(parts)

    # ── similarity ───────────────────────────────────────────────────

    def _soft_edit_distance(self, p1: str, p2: str) -> float:
        """
        Soft Levenshtein on phoneme strings.
        Near-pairs cost 0.5 instead of 1.0.
        Returns integer-equivalent cost (float for near-pairs).
        """
        n, m = len(p1), len(p2)
        if n == 0 and m == 0:
            return 0.0
        if n == 0:
            return float(m)
        if m == 0:
            return float(n)

        # DP with float costs
        INF = float("inf")
        prev_row = [float(j) for j in range(m + 1)]

        for i in range(1, n + 1):
            curr_row = [float(i)] + [INF] * m
            for j in range(1, m + 1):
                a, b = p1[i-1], p2[j-1]
                if a == b:
                    cost = 0.0
                elif (a, b) in NEAR_SET:
                    cost = 0.3   # near-pair: very cheap substitution
                else:
                    cost = 1.0
                diag = prev_row[j-1] + cost
                up   = prev_row[j]   + 1.0
                left = curr_row[j-1] + 1.0
                curr_row[j] = min(diag, up, left)
            prev_row = curr_row

        return prev_row[m]

    def phoneme_similarity(self, word1: str, word2: str) -> float:
        """
        Phoneme-level similarity score [0..1] between two Arabic words.
        Uses soft Levenshtein on phoneme tokens.
        """
        p1 = self.word_to_phonemes(word1)
        p2 = self.word_to_phonemes(word2)

        if not p1 and not p2:
            return 1.0
        if not p1 or not p2:
            return 0.0
        if p1 == p2:
            return 1.0

        dist = self._soft_edit_distance(p1, p2)
        max_len = max(len(p1), len(p2))
        return max(0.0, 1.0 - dist / max_len)

    def char_similarity(self, word1: str, word2: str) -> float:
        """Standard Levenshtein on normalized Arabic characters."""
        n1 = _arabic_normalize(word1)
        n2 = _arabic_normalize(word2)
        if n1 == n2:
            return 1.0
        if not n1 or not n2:
            return 0.0
        d = _lev_dist(n1, n2)
        return max(0.0, 1.0 - d / max(len(n1), len(n2)))

    # ── compare_words  (main public API) ─────────────────────────────

    def compare_words(
        self,
        word1: str,
        word2: str,
        char_weight:    float = 0.45,
        phoneme_weight: float = 0.55,
    ) -> Dict:
        """
        Full word comparison returning detailed result dict.

        Returns
        -------
        {
          "word":          <word1 (correct Quran word)>,
          "text_match":    <bool — exact normalized match>,
          "lev_score":     <0..1 char-level Levenshtein>,
          "phoneme_score": <0..1 phoneme-level soft-edit>,
          "final_score":   <0..1 weighted combination>,
          "phoneme1":      <phoneme string for word1>,
          "phoneme2":      <phoneme string for word2>,
          "layer":         "exact"|"char"|"phonetic"
        }
        """
        n1 = _arabic_normalize(word1)
        n2 = _arabic_normalize(word2)

        text_match = (n1 == n2)
        lev_score  = self.char_similarity(word1, word2)
        phon_score = self.phoneme_similarity(word1, word2)
        p1         = self.word_to_phonemes(word1)
        p2         = self.word_to_phonemes(word2)

        if text_match:
            final  = 1.0
            layer  = "exact"
        elif lev_score >= 0.90:
            final  = lev_score
            layer  = "char"
        else:
            final  = char_weight * lev_score + phoneme_weight * phon_score
            layer  = "phonetic"

        return {
            "word":          word1,
            "said":          word2,
            "text_match":    text_match,
            "lev_score":     round(lev_score, 4),
            "phoneme_score": round(phon_score, 4),
            "final_score":   round(min(1.0, final), 4),
            "phoneme1":      p1,
            "phoneme2":      p2,
            "layer":         layer,
        }

    # ── sentence-level similarity ─────────────────────────────────────

    def sentence_similarity(self, text1: str, text2: str) -> float:
        """
        Average phoneme similarity across aligned word pairs.
        Simple zip-alignment (equal-length assumption).
        """
        words1 = _arabic_normalize(text1).split()
        words2 = _arabic_normalize(text2).split()
        if not words1 and not words2:
            return 1.0
        if not words1 or not words2:
            return 0.0
        pairs  = list(zip(words1, words2))
        scores = [self.phoneme_similarity(w1, w2) for w1, w2 in pairs]
        # Penalise length difference
        len_penalty = min(len(words1), len(words2)) / max(len(words1), len(words2))
        return sum(scores) / len(words1) * len_penalty

    # ── sequence comparison (for pipeline use) ────────────────────────

    def compare_sequences(
        self,
        ref_words:  List[str],   # normalized Quran words
        hyp_words:  List[str],   # normalized user words
    ) -> List[Dict]:
        """
        Compare two aligned word sequences and return per-word results.
        Assumes sequences are already DP-aligned (None = gap).
        """
        results = []
        for rw, hw in zip(ref_words, hyp_words):
            if rw is None:
                results.append({"type": "extra", "said": hw})
            elif hw is None:
                results.append({
                    "type": "missing",
                    "word": rw,
                    "phoneme": self.word_to_phonemes(rw),
                })
            else:
                results.append(self.compare_words(rw, hw))
        return results


# ── singleton ─────────────────────────────────────────────────────────
phoneme_mapper = PhonemeMapper()


# ─────────────────────────────────────────────────────────────────────
# DEMO
# ─────────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    pm = PhonemeMapper()

    tests = [
        ("قال",     "كال",     "velar swap ق↔ك"),
        ("خير",     "خيل",     "r→l substitution"),
        ("الصراط",  "السراط",  "emphatic S↔s"),
        ("العالمين","العلمين",  "missing alef (Whisper error)"),
        ("نستعين",  "نستعن",   "missing ya ending"),
        ("مالك",    "ملك",     "missing alef-lam"),
        ("الرحيم",  "الرحيم",  "identical"),
    ]

    print("Phoneme Mapper Demo\n" + "="*60)
    for w1, w2, note in tests:
        r = pm.compare_words(w1, w2)
        print(f"  [{note}]")
        print(f"    {w1} ({r['phoneme1']})  ↔  {w2} ({r['phoneme2']})")
        print(f"    lev={r['lev_score']:.2f}  phon={r['phoneme_score']:.2f}"
              f"  final={r['final_score']:.2f}  match={r['text_match']}"
              f"  layer={r['layer']}")
        print()
