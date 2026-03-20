"""
=================================================================
MULTI-LAYER QURAN COMPARISON ENGINE  v2  (Production Upgrade)
=================================================================

Layer 1 — Exact match       (normalised)
Layer 2 — Fuzzy match       (Levenshtein char-level)
Layer 3 — Phonetic match    (Arabic phoneme groups)
Layer 4 — DP alignment      (insertions / deletions / skips)

NEW word statuses
  correct        ≥ 0.85 similarity
  almost_correct  0.65–0.84  (phonetically close — encourage user)
  wrong          0.40–0.64
  missing        < 0.40 or absent

NEW output fields
  confidence     per-word AI confidence
  error_type     missing | pronunciation | order | extra
  layer_used     which engine layer caught the match
"""

import re
from dataclasses import dataclass, field
from enum import Enum
from typing import List, Optional, Dict, Tuple

import Levenshtein

from .stt_corrector import PHONEME_MAP, PHONEME_GROUPS, phoneme_distance


# ─────────────────────────────────────────────────────────────────────
# ENUMS & MODELS
# ─────────────────────────────────────────────────────────────────────

class WordStatus(str, Enum):
    CORRECT        = "correct"
    ALMOST_CORRECT = "almost_correct"
    WRONG          = "wrong"
    MISSING        = "missing"
    EXTRA          = "extra"


class ErrorType(str, Enum):
    NONE          = "none"
    MISSING       = "missing"
    PRONUNCIATION = "pronunciation"
    ORDER         = "order"
    EXTRA         = "extra"


@dataclass
class WordResult:
    position:        int
    correct_word:    str          # Uthmani display word
    correct_norm:    str          # normalised for comparison
    said_word:       Optional[str] = None
    status:          WordStatus    = WordStatus.MISSING
    similarity:      float         = 0.0
    phonetic_sim:    float         = 0.0
    confidence:      float         = 0.0
    error_type:      ErrorType     = ErrorType.MISSING
    layer_used:      str           = "none"     # exact|fuzzy|phonetic|dp
    feedback:        str           = ""

    def to_dict(self) -> dict:
        return {
            "position":        self.position,
            "correct_word":    self.correct_word,
            "said_word":       self.said_word,
            "status":          self.status.value,
            "similarity":      round(self.similarity, 4),
            "phonetic_sim":    round(self.phonetic_sim, 4),
            "confidence":      round(self.confidence, 4),
            "error_type":      self.error_type.value,
            "layer_used":      self.layer_used,
            "feedback":        self.feedback,
        }


@dataclass
class ComparisonResultV2:
    surah_number:    int
    ayah_number:     int
    ayah_text:       str
    user_text:       str
    corrected_text:  str          # after STT post-processing

    words:           List[WordResult] = field(default_factory=list)
    correct:         List[int]        = field(default_factory=list)
    almost_correct:  List[int]        = field(default_factory=list)
    wrong:           List[dict]       = field(default_factory=list)
    missing:         List[int]        = field(default_factory=list)
    extra:           List[str]        = field(default_factory=list)

    accuracy_score:  float = 0.0    # 0–100 weighted
    word_accuracy:   float = 0.0    # pure exact-match %
    next_hint:       str   = ""
    overall_error_type: ErrorType = ErrorType.NONE
    feedback_message: str = ""

    total_words:     int = 0
    correct_count:   int = 0
    almost_count:    int = 0
    wrong_count:     int = 0
    missing_count:   int = 0

    processing_ms:   Optional[int] = None

    def to_dict(self) -> dict:
        return {
            "surah_number":    self.surah_number,
            "ayah_number":     self.ayah_number,
            "ayah_text":       self.ayah_text,
            "user_text":       self.user_text,
            "corrected_text":  self.corrected_text,
            "words":           [w.to_dict() for w in self.words],
            "correct":         self.correct,
            "almost_correct":  self.almost_correct,
            "wrong":           self.wrong,
            "missing":         self.missing,
            "extra":           self.extra,
            "accuracy_score":  round(self.accuracy_score, 2),
            "word_accuracy":   round(self.word_accuracy, 2),
            "next_hint":       self.next_hint,
            "overall_error_type": self.overall_error_type.value,
            "feedback_message": self.feedback_message,
            "total_words":     self.total_words,
            "correct_count":   self.correct_count,
            "almost_count":    self.almost_count,
            "wrong_count":     self.wrong_count,
            "missing_count":   self.missing_count,
            "processing_ms":   self.processing_ms,
        }


# ─────────────────────────────────────────────────────────────────────
# NORMALIZER
# ─────────────────────────────────────────────────────────────────────

class ArabicNormalizerV2:
    TASHKEEL = re.compile(
        r"[\u0610-\u061A\u064B-\u065F\u0670"
        r"\u06D6-\u06DC\u06DF-\u06E4\u06E7\u06E8\u06EA-\u06ED]"
    )
    TATWEEL  = re.compile(r"\u0640")
    ALEF_MAP = str.maketrans({"آ":"ا","أ":"ا","إ":"ا","ٱ":"ا","ٳ":"ا","ٵ":"ا"})
    MISC_MAP = str.maketrans({"ة":"ه","ى":"ي","ی":"ي"})

    def normalize(self, text: str) -> str:
        t = self.TASHKEEL.sub("", text)
        t = self.TATWEEL.sub("", t)
        t = t.translate(self.ALEF_MAP)
        t = t.translate(self.MISC_MAP)
        t = re.sub(r"[^\u0600-\u06FF\s]", "", t)
        return " ".join(t.split()).strip()

    def tokenize(self, text: str) -> List[str]:
        return self.normalize(text).split()


# ─────────────────────────────────────────────────────────────────────
# LAYER SIMILARITY FUNCTIONS
# ─────────────────────────────────────────────────────────────────────

def _lev_similarity(w1: str, w2: str) -> float:
    """Layer 2: char-level Levenshtein similarity."""
    if w1 == w2:
        return 1.0
    if not w1 or not w2:
        return 0.0
    d   = Levenshtein.distance(w1, w2)
    mxl = max(len(w1), len(w2))
    return max(0.0, 1.0 - d / mxl)


def _phonetic_similarity(w1: str, w2: str) -> float:
    """Layer 3: phoneme-group similarity (0..1, higher = more similar)."""
    return max(0.0, 1.0 - phoneme_distance(w1, w2))


def _combined_similarity(w1: str, w2: str) -> Tuple[float, float, str]:
    """
    Returns (similarity, phonetic_sim, layer_used).
    Priority: exact > fuzzy > phonetic.
    """
    if w1 == w2:
        return 1.0, 1.0, "exact"

    lev_sim  = _lev_similarity(w1, w2)
    phon_sim = _phonetic_similarity(w1, w2)

    # If lev is high, trust it
    if lev_sim >= 0.70:
        return lev_sim, phon_sim, "fuzzy"

    # Phonetic boost: if phoneme groups are close, raise combined score
    combined = lev_sim * 0.6 + phon_sim * 0.4
    return combined, phon_sim, "phonetic"


# ─────────────────────────────────────────────────────────────────────
# DP WORD ALIGNER  (Layer 4)
# ─────────────────────────────────────────────────────────────────────

class DPAligner:
    """
    Smith-Waterman-inspired DP aligner for word sequences.
    Handles insertions, deletions, substitutions.
    Returns alignment: List of (ref_word | None, hyp_word | None).
    """

    MATCH_BONUS   =  2.0
    MISMATCH_COST = -1.0
    GAP_COST      = -1.0

    @classmethod
    def align(cls, ref: List[str], hyp: List[str],
              sim_fn=None) -> List[Tuple[Optional[str], Optional[str]]]:
        if sim_fn is None:
            sim_fn = lambda a, b: 1.0 if a == b else _lev_similarity(a, b)

        n, m = len(ref), len(hyp)
        INF  = float("inf")

        # Costs: 0=diag, 1=up(del), 2=left(ins)
        dp   = [[0.0] * (m + 1) for _ in range(n + 1)]
        back = [[(0, 0)] * (m + 1) for _ in range(n + 1)]

        for i in range(1, n + 1):
            dp[i][0] = i * cls.GAP_COST
        for j in range(1, m + 1):
            dp[0][j] = j * cls.GAP_COST

        for i in range(1, n + 1):
            for j in range(1, m + 1):
                sim    = sim_fn(ref[i-1], hyp[j-1])
                diag   = dp[i-1][j-1] + (cls.MATCH_BONUS if sim >= 0.85
                                          else cls.MISMATCH_COST * (1 - sim))
                up     = dp[i-1][j]   + cls.GAP_COST
                left   = dp[i][j-1]   + cls.GAP_COST

                best   = max(diag, up, left)
                dp[i][j] = best
                if best == diag:
                    back[i][j] = (i-1, j-1)
                elif best == up:
                    back[i][j] = (i-1, j)
                else:
                    back[i][j] = (i, j-1)

        # Traceback
        align: List[Tuple[Optional[str], Optional[str]]] = []
        i, j = n, m
        while i > 0 or j > 0:
            if i > 0 and j > 0:
                pi, pj = back[i][j]
                if pi == i-1 and pj == j-1:
                    align.append((ref[i-1], hyp[j-1]))
                    i, j = pi, pj
                elif pi == i-1:
                    align.append((ref[i-1], None))
                    i = pi
                else:
                    align.append((None, hyp[j-1]))
                    j = pj
            elif i > 0:
                align.append((ref[i-1], None))
                i -= 1
            else:
                align.append((None, hyp[j-1]))
                j -= 1

        align.reverse()
        return align


# ─────────────────────────────────────────────────────────────────────
# SMART FEEDBACK GENERATOR
# ─────────────────────────────────────────────────────────────────────

class SmartFeedback:
    """
    Generates contextual, adaptive Arabic feedback messages
    based on result patterns and mistake history.
    """

    @staticmethod
    def for_word(wr: WordResult) -> str:
        if wr.status == WordStatus.CORRECT:
            return ""
        if wr.status == WordStatus.ALMOST_CORRECT:
            return f"قريب جداً — تحقق من نطق «{wr.correct_word}»"
        if wr.status == WordStatus.WRONG:
            if wr.phonetic_sim >= 0.65:
                return f"نطق مشابه — الصحيح: «{wr.correct_word}»"
            return f"الكلمة الصحيحة: «{wr.correct_word}»"
        if wr.status == WordStatus.MISSING:
            return f"الكلمة المفقودة: «{wr.correct_word}»"
        return ""

    @staticmethod
    def overall(result: "ComparisonResultV2",
                mistake_history: Optional[Dict] = None) -> str:
        s  = result.accuracy_score
        mc = result.missing_count
        wc = result.wrong_count
        ac = result.almost_count

        if s == 100:
            return "ممتاز! 🌟 الآية صحيحة تماماً — أحسنت"
        if s >= 90:
            return f"رائع! دقة {s:.0f}% — تقريباً مثالي"
        if s >= 80:
            if ac > 0:
                return f"جيد جداً! دقة {s:.0f}% — انتبه لنطق {ac} كلمة"
            return f"جيد جداً! دقة {s:.0f}% — أصلح الكلمات الخاطئة"
        if s >= 60:
            if mc > wc:
                return f"جيد. دقة {s:.0f}% — يوجد {mc} كلمة محذوفة"
            return f"جيد. دقة {s:.0f}% — يوجد {wc} كلمة خاطئة"
        if s >= 40:
            return f"تحتاج تحسين. دقة {s:.0f}% — راجع الآية مرة أخرى"
        return f"حاول مجدداً. دقة {s:.0f}% — استمع للتلاوة أولاً"

    @staticmethod
    def error_type(result: "ComparisonResultV2") -> ErrorType:
        if result.missing_count > result.wrong_count:
            return ErrorType.MISSING
        if result.wrong_count > 0:
            # check if majority are phonetically close → pronunciation issue
            phon_close = sum(
                1 for w in result.words
                if w.status in (WordStatus.WRONG, WordStatus.ALMOST_CORRECT)
                and w.phonetic_sim >= 0.60
            )
            if phon_close >= result.wrong_count * 0.6:
                return ErrorType.PRONUNCIATION
            return ErrorType.PRONUNCIATION
        if result.extra:
            return ErrorType.EXTRA
        return ErrorType.NONE


# ─────────────────────────────────────────────────────────────────────
# MAIN ENGINE  v2
# ─────────────────────────────────────────────────────────────────────

CORRECT_THRESHOLD = 0.85
ALMOST_THRESHOLD  = 0.65
WRONG_THRESHOLD   = 0.40


class QuranComparisonEngineV2:
    """
    Production-grade multi-layer Quran comparison engine.

    Usage
    -----
    engine = QuranComparisonEngineV2()
    result = engine.compare(
        ayah_text       = "ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ",
        user_text       = "الحمد لله رب العلمين",
        ayah_words_norm = ["الحمد","لله","رب","العالمين"],
        surah_number    = 1,
        ayah_number     = 2,
    )
    print(result.to_dict())
    """

    def __init__(self):
        self._norm    = ArabicNormalizerV2()
        self._aligner = DPAligner()
        self._fb      = SmartFeedback()

    # ── public compare ───────────────────────────────────────────────
    def compare(
        self,
        ayah_text:       str,
        user_text:       str,
        ayah_words_uthmani: Optional[List[str]] = None,
        ayah_words_norm:    Optional[List[str]] = None,
        surah_number:    int = 0,
        ayah_number:     int = 0,
        corrected_text:  Optional[str] = None,
        processing_ms:   Optional[int] = None,
    ) -> ComparisonResultV2:

        # ── normalise ────────────────────────────────────────────────
        ref_words_norm = ayah_words_norm or self._norm.tokenize(ayah_text)
        ref_words_disp = ayah_words_uthmani or ayah_text.split()
        hyp_text       = corrected_text or user_text
        hyp_words_norm = self._norm.tokenize(hyp_text)

        result = ComparisonResultV2(
            surah_number   = surah_number,
            ayah_number    = ayah_number,
            ayah_text      = ayah_text,
            user_text      = user_text,
            corrected_text = hyp_text,
            total_words    = len(ref_words_norm),
            processing_ms  = processing_ms,
        )

        if not ref_words_norm:
            return result

        # ── DP alignment ─────────────────────────────────────────────
        alignment = self._aligner.align(
            ref_words_norm,
            hyp_words_norm,
            sim_fn=lambda a, b: _combined_similarity(a, b)[0],
        )

        # ── classify each aligned pair ───────────────────────────────
        word_results: List[WordResult] = []
        ref_idx = 0

        for ref_norm, hyp_norm in alignment:
            if ref_norm is not None:
                disp   = ref_words_disp[ref_idx] if ref_idx < len(ref_words_disp) else ref_norm
                pos    = ref_idx + 1

                if hyp_norm is None:
                    # pure deletion
                    wr = WordResult(
                        position     = pos,
                        correct_word = disp,
                        correct_norm = ref_norm,
                        status       = WordStatus.MISSING,
                        error_type   = ErrorType.MISSING,
                        layer_used   = "dp",
                    )
                else:
                    sim, phon, layer = _combined_similarity(ref_norm, hyp_norm)

                    if sim >= CORRECT_THRESHOLD:
                        status = WordStatus.CORRECT
                        etype  = ErrorType.NONE
                    elif sim >= ALMOST_THRESHOLD:
                        status = WordStatus.ALMOST_CORRECT
                        etype  = ErrorType.PRONUNCIATION
                    elif sim >= WRONG_THRESHOLD:
                        status = WordStatus.WRONG
                        etype  = ErrorType.PRONUNCIATION
                    else:
                        status = WordStatus.WRONG
                        etype  = ErrorType.PRONUNCIATION

                    wr = WordResult(
                        position     = pos,
                        correct_word = disp,
                        correct_norm = ref_norm,
                        said_word    = hyp_norm,
                        status       = status,
                        similarity   = sim,
                        phonetic_sim = phon,
                        confidence   = sim,
                        error_type   = etype,
                        layer_used   = layer,
                    )

                wr.feedback = self._fb.for_word(wr)
                word_results.append(wr)
                ref_idx += 1

            else:
                # insertion — extra word
                if hyp_norm:
                    result.extra.append(hyp_norm)

        result.words = word_results

        # ── aggregate ────────────────────────────────────────────────
        result.correct        = [w.position for w in word_results if w.status == WordStatus.CORRECT]
        result.almost_correct = [w.position for w in word_results if w.status == WordStatus.ALMOST_CORRECT]
        result.wrong          = [
            {"position": w.position, "correct": w.correct_word,
             "said": w.said_word, "similarity": round(w.similarity, 4),
             "phonetic_sim": round(w.phonetic_sim, 4), "layer": w.layer_used}
            for w in word_results if w.status in (WordStatus.WRONG,)
        ]
        result.missing        = [w.position for w in word_results if w.status == WordStatus.MISSING]

        result.correct_count  = len(result.correct)
        result.almost_count   = len(result.almost_correct)
        result.wrong_count    = len(result.wrong)
        result.missing_count  = len(result.missing)

        # ── score (weighted) ─────────────────────────────────────────
        n = result.total_words
        if n:
            exact_score    = result.correct_count
            almost_score   = result.almost_count * 0.80   # give 80% credit
            partial_score  = sum(
                w.similarity * 0.40
                for w in word_results
                if w.status == WordStatus.WRONG
            )
            result.accuracy_score = min(100.0,
                (exact_score + almost_score + partial_score) / n * 100)
            result.word_accuracy  = result.correct_count / n * 100

        # ── smart feedback ───────────────────────────────────────────
        result.overall_error_type = self._fb.error_type(result)
        result.feedback_message   = self._fb.overall(result)
        result.next_hint          = self._next_hint(word_results)

        return result

    def _next_hint(self, words: List[WordResult]) -> str:
        """First non-correct word (prefer almost_correct > wrong > missing)."""
        for status in (WordStatus.ALMOST_CORRECT, WordStatus.WRONG, WordStatus.MISSING):
            for w in words:
                if w.status == status:
                    return w.correct_word
        return ""

    # ── streaming partial compare ────────────────────────────────────
    def compare_partial(
        self,
        ayah_words_norm: List[str],
        ayah_words_uthmani: List[str],
        partial_hyp_words: List[str],
        surah_number: int = 0,
        ayah_number:  int = 0,
    ) -> dict:
        """
        Lightweight compare for WebSocket streaming.
        Processes only words seen so far — used for live highlighting.
        Returns a minimal dict suitable for 50 ms updates.
        """
        n = len(partial_hyp_words)
        if n == 0:
            return {"words": [], "current_position": 0}

        ref_slice  = ayah_words_norm[:n + 1]
        disp_slice = ayah_words_uthmani[:n + 1]

        word_out = []
        for i, (ref, hyp) in enumerate(zip(ref_slice, partial_hyp_words)):
            sim, phon, layer = _combined_similarity(ref, hyp)
            if sim >= CORRECT_THRESHOLD:
                status = "correct"
            elif sim >= ALMOST_THRESHOLD:
                status = "almost_correct"
            elif sim >= WRONG_THRESHOLD:
                status = "wrong"
            else:
                status = "missing"

            word_out.append({
                "position":    i + 1,
                "display":     disp_slice[i],
                "status":      status,
                "similarity":  round(sim, 3),
            })

        return {
            "words":            word_out,
            "current_position": n,
            "total_words":      len(ayah_words_norm),
        }


# ── singleton ────────────────────────────────────────────────────────
engine_v2 = QuranComparisonEngineV2()


# ── standalone demo ──────────────────────────────────────────────────
if __name__ == "__main__":
    E = QuranComparisonEngineV2()

    cases = [
        ("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ",
         "بسم الله الرحمن الرحيم",   "Perfect"),
        ("ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ",
         "الحمد لله رب العلمين",     "Wrong last word"),
        ("إِيَّاكَ نَعۡبُدُ وَإِيَّاكَ نَسۡتَعِينُ",
         "اياك نعبد",                "Missing 2 words"),
        ("مَٰلِكِ يَوۡمِ ٱلدِّينِ",
         "ملك يوم الدين",            "Almost-correct (ملك≈مالك)"),
        ("ٱهۡدِنَا ٱلصِّرَٰطَ ٱلۡمُسۡتَقِيمَ",
         "",                          "All missing"),
    ]

    print("Multi-Layer Engine v2 Demo\n" + "="*60)
    for ayah, user, note in cases:
        r = E.compare(ayah_text=ayah, user_text=user,
                      surah_number=1, ayah_number=1)
        print(f"\n  [{note}]")
        print(f"  Ayah : {ayah}")
        print(f"  User : {user or '(empty)'}")
        print(f"  Score: {r.accuracy_score:.1f}%  "
              f"({r.correct_count}✅ {r.almost_count}🟡 "
              f"{r.wrong_count}❌ {r.missing_count}⬜)")
        print(f"  Hint : {r.next_hint or '—'}")
        print(f"  FB   : {r.feedback_message}")
        for w in r.words:
            icon = {"correct":"✅","almost_correct":"🟡","wrong":"❌","missing":"⬜"}.get(w.status.value,"?")
            said = f"→ said '{w.said_word}'" if w.said_word and w.status.value != "correct" else ""
            print(f"    {icon} [{w.position}] {w.correct_word} {said}  "
                  f"(sim={w.similarity:.2f} phon={w.phonetic_sim:.2f} layer={w.layer_used})")
