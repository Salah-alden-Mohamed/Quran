"""
=================================================================
HYBRID SCORING ENGINE  —  scoring_engine.py
=================================================================
Combines three matching layers into one unified score:

  Score = 0.50 × TextMatch   (exact + fuzzy Levenshtein)
        + 0.30 × PhonemeMatch (soft phoneme-level Lev)
        + 0.20 × TajweedMatch (tajweed rule overlap)

Per-word output example:
  {
    "word":          "قَالَ",
    "said":          "كال",
    "text_score":    0.67,
    "phoneme_score": 0.90,
    "tajweed_score": 0.50,
    "final_score":   0.77,
    "confidence":    "medium"
  }

Session output example:
  {
    "final_score":  0.87,
    "confidence":   "high",
    "text_acc":     0.75,
    "phoneme_acc":  0.91,
    "tajweed_acc":  0.85
  }
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from typing import List, Dict, Optional, Tuple

from core.phonetic_normalizer import phonetic_normalizer
from core.phoneme_mapper       import phoneme_mapper
from core.tajweed_rules_engine import tajweed_engine, TajweedRule

# ─────────────────────────────────────────────────────────────────────
# WEIGHTS
# ─────────────────────────────────────────────────────────────────────
TEXT_WEIGHT    = 0.50
PHONEME_WEIGHT = 0.30
TAJWEED_WEIGHT = 0.20

CORRECT_THRESHOLD       = 0.85
ALMOST_CORRECT_THRESHOLD = 0.65
WRONG_THRESHOLD         = 0.40


# ─────────────────────────────────────────────────────────────────────
# WORD SCORE MODEL
# ─────────────────────────────────────────────────────────────────────

@dataclass
class WordScore:
    position:       int
    correct_word:   str         # Uthmani
    said_word:      Optional[str]
    text_score:     float = 0.0
    phoneme_score:  float = 0.0
    tajweed_score:  float = 0.0
    final_score:    float = 0.0
    confidence:     str   = "low"    # low | medium | high | perfect
    status:         str   = "missing" # correct | almost_correct | wrong | missing
    error_category: str   = "missing" # missing | wrong_word | pronunciation | tajweed | extra
    feedback:       str   = ""
    tajweed_rules:  List[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "position":       self.position,
            "correct_word":   self.correct_word,
            "said_word":      self.said_word,
            "text_score":     round(self.text_score, 4),
            "phoneme_score":  round(self.phoneme_score, 4),
            "tajweed_score":  round(self.tajweed_score, 4),
            "final_score":    round(self.final_score, 4),
            "confidence":     self.confidence,
            "status":         self.status,
            "error_category": self.error_category,
            "feedback":       self.feedback,
            "tajweed_rules":  self.tajweed_rules,
        }


# ─────────────────────────────────────────────────────────────────────
# SESSION SCORE MODEL
# ─────────────────────────────────────────────────────────────────────

@dataclass
class SessionScore:
    surah_number:   int
    ayah_number:    int
    ayah_text:      str
    user_text:      str
    corrected_text: str

    words:          List[WordScore] = field(default_factory=list)

    final_score:    float = 0.0   # 0–100
    text_acc:       float = 0.0
    phoneme_acc:    float = 0.0
    tajweed_acc:    float = 0.0
    confidence:     str   = "low"
    word_accuracy:  float = 0.0   # pure exact %

    correct_count:  int = 0
    almost_count:   int = 0
    wrong_count:    int = 0
    missing_count:  int = 0
    extra_count:    int = 0
    total_words:    int = 0

    next_hint:         str = ""
    overall_error:     str = "none"
    feedback_message:  str = ""
    tajweed_summary:   Dict[str, int] = field(default_factory=dict)
    processing_ms:     int = 0

    def to_dict(self) -> dict:
        return {
            "surah_number":    self.surah_number,
            "ayah_number":     self.ayah_number,
            "ayah_text":       self.ayah_text,
            "user_text":       self.user_text,
            "corrected_text":  self.corrected_text,
            "words":           [w.to_dict() for w in self.words],
            "final_score":     round(self.final_score, 2),
            "text_acc":        round(self.text_acc, 2),
            "phoneme_acc":     round(self.phoneme_acc, 2),
            "tajweed_acc":     round(self.tajweed_acc, 2),
            "confidence":      self.confidence,
            "word_accuracy":   round(self.word_accuracy, 2),
            "correct_count":   self.correct_count,
            "almost_count":    self.almost_count,
            "wrong_count":     self.wrong_count,
            "missing_count":   self.missing_count,
            "extra_count":     self.extra_count,
            "total_words":     self.total_words,
            "next_hint":       self.next_hint,
            "overall_error":   self.overall_error,
            "feedback_message": self.feedback_message,
            "tajweed_summary": self.tajweed_summary,
            "processing_ms":   self.processing_ms,
        }


# ─────────────────────────────────────────────────────────────────────
# ERROR CLASSIFIER
# ─────────────────────────────────────────────────────────────────────

class ErrorClassifier:
    """
    Classifies each word-level mismatch into one of:
      missing        — word entirely absent from user output
      wrong_word     — completely different word (low all scores)
      pronunciation  — phonetically close but text mismatch
      tajweed        — text correct but tajweed rule violated
      extra          — user said extra word not in ayah
    """

    @staticmethod
    def classify_word(ws: WordScore) -> str:
        if ws.said_word is None:
            return "missing"
        if ws.text_score >= CORRECT_THRESHOLD:
            # Text OK — any issue is tajweed-only
            if ws.tajweed_score < 0.5:
                return "tajweed"
            return "none"
        if ws.phoneme_score >= 0.65 and ws.text_score < CORRECT_THRESHOLD:
            return "pronunciation"   # sounds right, spelling differs
        if ws.final_score < WRONG_THRESHOLD:
            return "wrong_word"
        return "pronunciation"

    @staticmethod
    def classify_overall(session: SessionScore) -> str:
        """Dominant error across the ayah."""
        if session.missing_count > session.wrong_count:
            return "missing"
        counts: Dict[str, int] = {}
        for w in session.words:
            counts[w.error_category] = counts.get(w.error_category, 0) + 1
        counts.pop("none",    None)
        counts.pop("missing", None)
        if not counts:
            return "none"
        return max(counts, key=lambda k: counts[k])


# ─────────────────────────────────────────────────────────────────────
# SMART FEEDBACK GENERATOR
# ─────────────────────────────────────────────────────────────────────

class FeedbackGenerator:
    """
    Generates Arabic feedback messages tied to Tajweed rules
    and error categories.
    """

    # Tajweed-specific messages
    TAJWEED_MSG = {
        "ghunna":              "انتبه للغنة",
        "qalqalah":            "انتبه للقلقلة",
        "madd":                "مد ناقص أو زائد",
        "idgham_bi_ghunna":    "يجب إدغام النون بغنة",
        "idgham_bila_ghunna":  "يجب إدغام النون بلا غنة",
        "ikhfa":               "يجب إخفاء النون",
        "iqlab":               "يجب إقلاب النون ميماً",
        "izhar":               "يجب إظهار النون حلقياً",
        "lam_shams":           "انتبه للام الشمسية",
        "lam_qamar":           "انتبه للام القمرية",
        "meem_sakt":           "يجب إخفاء الميم شفوياً",
    }

    ERROR_MSG = {
        "missing":       "الكلمة غائبة",
        "wrong_word":    "الكلمة خاطئة تماماً",
        "pronunciation": "نطق قريب — راجع المخرج",
        "tajweed":       "خطأ تجويدي",
        "none":          "",
    }

    def word_feedback(self, ws: WordScore) -> str:
        """Single-word feedback string."""
        if ws.status == "correct":
            return ""
        if ws.status == "missing":
            return f"الكلمة المفقودة: «{ws.correct_word}»"

        parts = []

        # Tajweed rule messages
        for rule in ws.tajweed_rules:
            msg = self.TAJWEED_MSG.get(rule)
            if msg:
                parts.append(msg)

        # Error category
        cat_msg = self.ERROR_MSG.get(ws.error_category, "")
        if cat_msg:
            parts.append(cat_msg)

        if ws.status == "almost_correct":
            parts.insert(0, f"قريب جداً من «{ws.correct_word}»")
        elif ws.status == "wrong":
            parts.insert(0, f"الصحيح: «{ws.correct_word}»")

        return " — ".join(parts) if parts else ""

    def overall_feedback(self, session: SessionScore) -> str:
        s  = session.final_score
        mc = session.missing_count
        wc = session.wrong_count
        ac = session.almost_count

        if s == 100:
            return "ممتاز! 🌟 الآية صحيحة تماماً"
        if s >= 90:
            return f"رائع! دقة {s:.0f}% — تقريباً مثالي"
        if s >= 80:
            if ac > 0:
                return f"جيد جداً! دقة {s:.0f}% — {ac} كلمة تحتاج مراجعة نطق"
            return f"جيد جداً! دقة {s:.0f}%"
        if s >= 60:
            if mc > wc:
                return f"جيد. دقة {s:.0f}% — {mc} كلمة محذوفة"
            return f"جيد. دقة {s:.0f}% — {wc} كلمة خاطئة"
        if s >= 40:
            return f"تحتاج تحسين. دقة {s:.0f}% — راجع الآية"
        return f"حاول مجدداً. دقة {s:.0f}% — استمع أولاً"

    def tajweed_feedback(self, session: SessionScore) -> List[str]:
        """List of unique tajweed-specific messages for this ayah."""
        seen, msgs = set(), []
        for w in session.words:
            for rule in w.tajweed_rules:
                if rule not in seen:
                    seen.add(rule)
                    msg = self.TAJWEED_MSG.get(rule)
                    if msg:
                        msgs.append(msg)
        return msgs


# ─────────────────────────────────────────────────────────────────────
# TAJWEED SCORER  (word-level tajweed correctness)
# ─────────────────────────────────────────────────────────────────────

class TajweedScorer:
    """
    Compares which tajweed rules the correct word carries
    and estimates whether user's word respects them.

    Heuristic: if word is phonetically correct (phoneme_score≥0.75)
    we give full tajweed credit; otherwise partial.
    """

    def score(self, correct_word: str, said_word: Optional[str],
              phoneme_score: float) -> Tuple[float, List[str]]:
        """
        Returns (tajweed_score 0..1, list_of_rule_keys).
        """
        rules = tajweed_engine.get_word_rules(correct_word)
        if not rules:
            return 1.0, []   # no tajweed rule → perfect by default

        if said_word is None:
            return 0.0, rules   # missing word → no tajweed

        # If phonetically close, assume tajweed is partially preserved
        if phoneme_score >= 0.85:
            return 1.0, rules
        elif phoneme_score >= 0.65:
            return 0.70, rules
        elif phoneme_score >= 0.40:
            return 0.40, rules
        return 0.0, rules


# ─────────────────────────────────────────────────────────────────────
# HYBRID SCORING ENGINE
# ─────────────────────────────────────────────────────────────────────

class HybridScoringEngine:
    """
    Main engine combining:
      TextMatch   (phonetic_normalizer + phoneme_mapper char layer)
      PhonemeMatch (phoneme_mapper soft-phoneme layer)
      TajweedMatch (tajweed_engine rule detection)

    Formula per word:
      final = TEXT_WEIGHT * text_score
            + PHONEME_WEIGHT * phoneme_score
            + TAJWEED_WEIGHT * tajweed_score
    """

    def __init__(self):
        self._feedback  = FeedbackGenerator()
        self._classifier = ErrorClassifier()
        self._taj_scorer = TajweedScorer()

    # ── public compare ───────────────────────────────────────────────

    def compare(
        self,
        ayah_text:           str,
        user_text:           str,
        corrected_text:      str,
        surah_number:        int = 0,
        ayah_number:         int = 0,
        ayah_words_uthmani:  Optional[List[str]] = None,
        ayah_words_norm:     Optional[List[str]] = None,
        alignment:           Optional[List[Tuple]] = None,
    ) -> SessionScore:
        """
        Full hybrid comparison.

        alignment: list of (ref_norm, hyp_norm) pairs from DP aligner.
                   If None, a simple zip alignment is used.
        """
        t0 = time.time()

        ref_words_disp = ayah_words_uthmani or ayah_text.split()
        ref_words_norm = ayah_words_norm or \
            phonetic_normalizer.tokenize(ayah_text)
        hyp_words_norm = phonetic_normalizer.tokenize(corrected_text or user_text)

        session = SessionScore(
            surah_number   = surah_number,
            ayah_number    = ayah_number,
            ayah_text      = ayah_text,
            user_text      = user_text,
            corrected_text = corrected_text or user_text,
            total_words    = len(ref_words_norm),
        )

        if not ref_words_norm:
            session.feedback_message = self._feedback.overall_feedback(session)
            return session

        # Use provided alignment or fall back to simple zip
        if alignment is not None:
            pairs = alignment
        else:
            pairs = self._zip_align(ref_words_norm, hyp_words_norm)

        word_results: List[WordScore] = []
        ref_idx = 0

        for ref_norm, hyp_norm in pairs:
            if ref_norm is not None:
                disp = ref_words_disp[ref_idx] if ref_idx < len(ref_words_disp) \
                       else ref_norm
                pos  = ref_idx + 1

                ws = self._score_word(disp, ref_norm, hyp_norm, pos)
                word_results.append(ws)
                ref_idx += 1
            else:
                # Extra word
                if hyp_norm:
                    session.extra_count += 1

        session.words = word_results

        # Aggregate
        self._aggregate(session)

        # Overall error + feedback
        session.overall_error    = self._classifier.classify_overall(session)
        session.feedback_message = self._feedback.overall_feedback(session)
        session.next_hint        = self._next_hint(word_results)
        session.processing_ms    = int((time.time() - t0) * 1000)

        return session

    # ── word scoring ─────────────────────────────────────────────────

    def _score_word(self, disp: str, ref_norm: str,
                    hyp_norm: Optional[str], pos: int) -> WordScore:
        ws = WordScore(position=pos, correct_word=disp, said_word=hyp_norm)

        if hyp_norm is None:
            ws.status         = "missing"
            ws.error_category = "missing"
            ws.feedback       = f"الكلمة المفقودة: «{disp}»"
            return ws

        # Layer 1 — text (char-level Levenshtein on normalized)
        cmp = phoneme_mapper.compare_words(ref_norm, hyp_norm)
        ws.text_score    = cmp["lev_score"]
        ws.phoneme_score = cmp["phoneme_score"]

        # Layer 2 — tajweed
        taj_score, rules = self._taj_scorer.score(disp, hyp_norm, ws.phoneme_score)
        ws.tajweed_score  = taj_score
        ws.tajweed_rules  = rules

        # Hybrid score
        ws.final_score = (
            TEXT_WEIGHT    * ws.text_score    +
            PHONEME_WEIGHT * ws.phoneme_score +
            TAJWEED_WEIGHT * ws.tajweed_score
        )
        ws.final_score = min(1.0, ws.final_score)

        # Status
        if ws.final_score >= CORRECT_THRESHOLD:
            ws.status = "correct"
        elif ws.final_score >= ALMOST_CORRECT_THRESHOLD:
            ws.status = "almost_correct"
        elif ws.final_score >= WRONG_THRESHOLD:
            ws.status = "wrong"
        else:
            ws.status = "wrong"

        # Confidence
        ws.confidence = self._confidence_label(ws.final_score)

        # Error category
        ws.error_category = self._classifier.classify_word(ws)

        # Feedback
        ws.feedback = self._feedback.word_feedback(ws)

        return ws

    # ── aggregation ──────────────────────────────────────────────────

    def _aggregate(self, session: SessionScore):
        words = session.words
        if not words:
            return

        n = len(words)
        session.correct_count  = sum(1 for w in words if w.status == "correct")
        session.almost_count   = sum(1 for w in words if w.status == "almost_correct")
        session.wrong_count    = sum(1 for w in words if w.status == "wrong")
        session.missing_count  = sum(1 for w in words if w.status == "missing")
        session.word_accuracy  = session.correct_count / n * 100

        # Weighted accuracy per layer
        session.text_acc    = sum(w.text_score    for w in words) / n * 100
        session.phoneme_acc = sum(w.phoneme_score for w in words) / n * 100
        session.tajweed_acc = sum(w.tajweed_score for w in words) / n * 100

        # Hybrid final score
        session.final_score = (
            TEXT_WEIGHT    * session.text_acc    +
            PHONEME_WEIGHT * session.phoneme_acc +
            TAJWEED_WEIGHT * session.tajweed_acc
        )
        session.final_score = min(100.0, session.final_score)
        session.confidence  = self._confidence_label(session.final_score / 100)

        # Tajweed summary
        taj_sum: Dict[str, int] = {}
        for w in words:
            for r in w.tajweed_rules:
                taj_sum[r] = taj_sum.get(r, 0) + 1
        session.tajweed_summary = taj_sum

    # ── helpers ──────────────────────────────────────────────────────

    @staticmethod
    def _zip_align(ref: List[str], hyp: List[str]) \
            -> List[Tuple[Optional[str], Optional[str]]]:
        """
        Simple alignment: pad shorter list with None.
        """
        pairs = []
        for i in range(max(len(ref), len(hyp))):
            r = ref[i] if i < len(ref) else None
            h = hyp[i] if i < len(hyp) else None
            pairs.append((r, h))
        return pairs

    @staticmethod
    def _confidence_label(score: float) -> str:
        if score >= 0.90:
            return "perfect" if score >= 0.98 else "high"
        if score >= 0.70:
            return "medium"
        if score >= 0.40:
            return "low"
        return "very_low"

    @staticmethod
    def _next_hint(words: List[WordScore]) -> str:
        for status in ("almost_correct", "wrong", "missing"):
            for w in words:
                if w.status == status:
                    return w.correct_word
        return ""


# ── singleton ─────────────────────────────────────────────────────────
scoring_engine = HybridScoringEngine()


# ─────────────────────────────────────────────────────────────────────
# DEMO
# ─────────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    eng = HybridScoringEngine()

    cases = [
        ("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ",
         "بسم الله الرحمن الرحيم",   "Perfect"),
        ("ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ",
         "الحمد لله رب العلمين",     "Wrong last word (Whisper error)"),
        ("إِيَّاكَ نَعۡبُدُ وَإِيَّاكَ نَسۡتَعِينُ",
         "اياك نعبد",                "Missing 2 words"),
        ("مَٰلِكِ يَوۡمِ ٱلدِّينِ",
         "ملك يوم الدين",            "almost_correct: ملك≈مالك"),
    ]

    print("Hybrid Scoring Engine Demo\n" + "="*60)
    for ayah, user, note in cases:
        r = eng.compare(
            ayah_text=ayah, user_text=user,
            corrected_text=user,
            surah_number=1, ayah_number=1,
        )
        print(f"\n  [{note}]")
        print(f"  Score: {r.final_score:.1f}%  "
              f"(text={r.text_acc:.1f}% phon={r.phoneme_acc:.1f}%"
              f" taj={r.tajweed_acc:.1f}%)  conf={r.confidence}")
        print(f"  FB:    {r.feedback_message}")
        print(f"  Hint:  {r.next_hint or '—'}")
        for w in r.words:
            icon = {"correct":"✅","almost_correct":"🟡","wrong":"❌","missing":"⬜"}.get(w.status,"?")
            said = f"→ '{w.said_word}'" if w.said_word and w.status != "correct" else ""
            print(f"    {icon} [{w.position}] {w.correct_word} {said}  "
                  f"(T={w.text_score:.2f} P={w.phoneme_score:.2f}"
                  f" Tj={w.tajweed_score:.2f} F={w.final_score:.2f}"
                  f" {w.error_category})")
