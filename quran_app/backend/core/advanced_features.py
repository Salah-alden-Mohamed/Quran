"""
=================================================================
ADVANCED FEATURES  —  advanced_features.py
=================================================================
Implements three advanced features:

1. MistakeMemory
   Per-user/session persistent mistake tracking.
   Stores word-level errors across ayahs and surfaces
   recurring mistakes for adaptive practice.

2. VoiceComparison
   Compares user's phoneme sequence against the "ideal" phoneme
   sequence (derived from Uthmani text).  Returns similarity
   score plus per-phoneme diff for detailed feedback.

3. AdaptiveDifficulty
   Tracks rolling accuracy and adjusts difficulty level:
     Level 1 — Word-by-word with full hints
     Level 2 — Phrase-by-phrase, partial hints
     Level 3 — Full ayah, minimal hints
     Level 4 — Full ayah, no hints (exam mode)
   Transitions up when rolling accuracy ≥ 90% (3 consecutive).
   Transitions down when rolling accuracy < 50% (2 consecutive).

4. SlowModeProcessor
   Detects if user is reciting too fast/too slow and gives pacing
   feedback.  Works from audio duration + word count.
"""

from __future__ import annotations

import time
from collections import defaultdict, deque
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple, Deque

from core.phoneme_mapper import phoneme_mapper


# ─────────────────────────────────────────────────────────────────────
# 1. MISTAKE MEMORY
# ─────────────────────────────────────────────────────────────────────

@dataclass
class MistakeRecord:
    surah:       int
    ayah:        int
    word:        str          # correct Uthmani word
    said:        Optional[str]
    error_type:  str          # missing | wrong_word | pronunciation | tajweed
    score:       float
    timestamp:   float = field(default_factory=time.time)

    def to_dict(self) -> dict:
        return {
            "surah":      self.surah,
            "ayah":       self.ayah,
            "word":       self.word,
            "said":       self.said,
            "error_type": self.error_type,
            "score":      round(self.score, 3),
            "timestamp":  self.timestamp,
        }


class MistakeMemory:
    """
    In-memory mistake tracker per user session.
    Persists across ayahs within a session.
    In production, swap self._store for a DB/Redis layer.
    """

    def __init__(self, max_records: int = 500):
        # {user_id: [MistakeRecord, ...]}
        self._store: Dict[str, Deque[MistakeRecord]] = defaultdict(
            lambda: deque(maxlen=max_records)
        )

    def record(
        self,
        user_id:    str,
        surah:      int,
        ayah:       int,
        word:       str,
        said:       Optional[str],
        error_type: str,
        score:      float,
    ):
        self._store[user_id].append(MistakeRecord(
            surah=surah, ayah=ayah,
            word=word, said=said,
            error_type=error_type, score=score,
        ))

    def get_mistakes(self, user_id: str,
                      limit: int = 20) -> List[dict]:
        records = list(self._store.get(user_id, []))
        records.sort(key=lambda r: r.timestamp, reverse=True)
        return [r.to_dict() for r in records[:limit]]

    def get_recurring(self, user_id: str,
                       min_count: int = 2) -> List[dict]:
        """
        Return words that appear as mistakes ≥ min_count times.
        """
        counts: Dict[str, int] = defaultdict(int)
        for r in self._store.get(user_id, []):
            counts[r.word] += 1
        recurring = [
            {"word": w, "count": c}
            for w, c in counts.items()
            if c >= min_count
        ]
        return sorted(recurring, key=lambda x: -x["count"])

    def get_summary(self, user_id: str) -> dict:
        records = list(self._store.get(user_id, []))
        if not records:
            return {"total": 0, "by_type": {}, "recurring": []}

        by_type: Dict[str, int] = defaultdict(int)
        for r in records:
            by_type[r.error_type] += 1

        return {
            "total":     len(records),
            "by_type":   dict(by_type),
            "recurring": self.get_recurring(user_id),
        }

    def clear(self, user_id: str):
        self._store.pop(user_id, None)

    def ingest_session_score(self, user_id: str,
                              session_result) -> int:
        """
        Auto-record all wrong/missing words from a SessionScore.
        Returns count of mistakes recorded.
        """
        count = 0
        for w in getattr(session_result, "words", []):
            if w.status not in ("correct",):
                self.record(
                    user_id    = user_id,
                    surah      = getattr(session_result, "surah_number", 0),
                    ayah       = getattr(session_result, "ayah_number", 0),
                    word       = w.correct_word,
                    said       = w.said_word,
                    error_type = w.error_category,
                    score      = w.final_score,
                )
                count += 1
        return count


# ─────────────────────────────────────────────────────────────────────
# 2. VOICE COMPARISON  (user vs ideal phoneme sequence)
# ─────────────────────────────────────────────────────────────────────

@dataclass
class PhonemeCompareResult:
    correct_phonemes: str
    user_phonemes:    str
    similarity:       float
    diff:             List[dict]   # per-phoneme alignment
    feedback:         str

    def to_dict(self) -> dict:
        return {
            "correct_phonemes": self.correct_phonemes,
            "user_phonemes":    self.user_phonemes,
            "similarity":       round(self.similarity, 4),
            "diff":             self.diff,
            "feedback":         self.feedback,
        }


class VoiceComparison:
    """
    Compares user phoneme sequence with ideal (Quran text) phoneme
    sequence at the character level of the phoneme string.

    Used for detailed post-session analysis ("you said 'k' but
    it should be 'q' — that's ق not ك").
    """

    def compare(
        self,
        correct_arabic: str,
        user_arabic:    str,
    ) -> PhonemeCompareResult:
        """
        Compare two Arabic texts at phoneme level.
        """
        p_correct = phoneme_mapper.text_to_phonemes(correct_arabic)
        p_user    = phoneme_mapper.text_to_phonemes(user_arabic)

        sim  = phoneme_mapper.sentence_similarity(correct_arabic, user_arabic)
        diff = self._phoneme_diff(p_correct, p_user)
        fb   = self._feedback(sim)

        return PhonemeCompareResult(
            correct_phonemes = p_correct,
            user_phonemes    = p_user,
            similarity       = sim,
            diff             = diff,
            feedback         = fb,
        )

    def compare_words(
        self,
        correct_word: str,
        user_word:    str,
    ) -> dict:
        cmp = phoneme_mapper.compare_words(correct_word, user_word)
        cmp["voice_feedback"] = self._word_feedback(cmp)
        return cmp

    @staticmethod
    def _phoneme_diff(p1: str, p2: str) -> List[dict]:
        """
        Simple character-level alignment diff for phoneme strings.
        Returns list of {"type": "match"|"sub"|"ins"|"del",
                          "correct": c, "user": u}
        """
        # Basic LCS-based diff
        tokens_1 = p1.split()
        tokens_2 = p2.split()

        diff = []
        i, j = 0, 0
        while i < len(tokens_1) or j < len(tokens_2):
            if i >= len(tokens_1):
                diff.append({"type": "ins", "correct": "", "user": tokens_2[j]})
                j += 1
            elif j >= len(tokens_2):
                diff.append({"type": "del", "correct": tokens_1[i], "user": ""})
                i += 1
            elif tokens_1[i] == tokens_2[j]:
                diff.append({"type": "match", "correct": tokens_1[i],
                              "user": tokens_2[j]})
                i += 1; j += 1
            else:
                diff.append({"type": "sub", "correct": tokens_1[i],
                              "user": tokens_2[j]})
                i += 1; j += 1
        return diff

    @staticmethod
    def _feedback(sim: float) -> str:
        if sim >= 0.95:
            return "نطق ممتاز — يطابق التلاوة الصحيحة"
        if sim >= 0.80:
            return "نطق جيد جداً — بعض الحروف تحتاج مراجعة"
        if sim >= 0.60:
            return "نطق مقبول — راجع مخارج الحروف"
        return "نطق يحتاج تحسين — استمع للمقرئ أولاً"

    @staticmethod
    def _word_feedback(cmp: dict) -> str:
        p1, p2 = cmp.get("phoneme1",""), cmp.get("phoneme2","")
        if cmp["text_match"]:
            return ""
        if cmp["phoneme_score"] >= 0.85:
            return f"النطق صحيح صوتياً، تحقق من الضبط"
        if cmp["phoneme_score"] >= 0.65:
            return f"قريب — أصوات مشابهة لكن ليست صحيحة"
        return f"النطق مختلف — الصحيح: {p1} / قلت: {p2}"


# ─────────────────────────────────────────────────────────────────────
# 3. ADAPTIVE DIFFICULTY
# ─────────────────────────────────────────────────────────────────────

@dataclass
class DifficultyState:
    level:          int   = 1    # 1..4
    rolling_scores: Deque[float] = field(
        default_factory=lambda: deque(maxlen=5)
    )
    consecutive_high: int = 0
    consecutive_low:  int = 0

    # Level metadata
    LEVEL_CONFIG = {
        1: {"name": "مبتدئ",      "hint": "full",    "chunk": 1},
        2: {"name": "متوسط",      "hint": "partial",  "chunk": 3},
        3: {"name": "متقدم",      "hint": "minimal",  "chunk": 7},
        4: {"name": "احترافي",    "hint": "none",     "chunk": 0},
    }

    def config(self) -> dict:
        return self.LEVEL_CONFIG[self.level]

    def to_dict(self) -> dict:
        return {
            "level":        self.level,
            "name":         self.config()["name"],
            "hint_mode":    self.config()["hint"],
            "chunk_size":   self.config()["chunk"],
            "rolling_avg":  self.rolling_avg,
        }

    @property
    def rolling_avg(self) -> float:
        if not self.rolling_scores:
            return 0.0
        return sum(self.rolling_scores) / len(self.rolling_scores)


class AdaptiveDifficulty:
    """
    Tracks rolling accuracy per user and adjusts difficulty level
    up/down automatically.

    UP transition:  rolling avg ≥ 90% for 3 consecutive ayahs
    DOWN transition: rolling avg < 50% for 2 consecutive ayahs
    """

    UPGRADE_THRESHOLD   = 90.0
    DOWNGRADE_THRESHOLD = 50.0
    UPGRADE_STREAK      = 3
    DOWNGRADE_STREAK    = 2

    def __init__(self):
        self._states: Dict[str, DifficultyState] = {}

    def get_state(self, user_id: str) -> DifficultyState:
        if user_id not in self._states:
            self._states[user_id] = DifficultyState()
        return self._states[user_id]

    def record_attempt(
        self,
        user_id:  str,
        accuracy: float,       # 0..100
    ) -> dict:
        """
        Record an attempt and possibly adjust level.
        Returns updated state dict + transition info.
        """
        state = self.get_state(user_id)
        state.rolling_scores.append(accuracy)

        transition = None

        if accuracy >= self.UPGRADE_THRESHOLD:
            state.consecutive_high += 1
            state.consecutive_low   = 0
            if (state.consecutive_high >= self.UPGRADE_STREAK
                    and state.level < 4):
                state.level           += 1
                state.consecutive_high = 0
                transition = "upgrade"
        elif accuracy < self.DOWNGRADE_THRESHOLD:
            state.consecutive_low  += 1
            state.consecutive_high  = 0
            if (state.consecutive_low >= self.DOWNGRADE_STREAK
                    and state.level > 1):
                state.level          -= 1
                state.consecutive_low = 0
                transition = "downgrade"
        else:
            state.consecutive_high = 0
            state.consecutive_low  = 0

        return {
            **state.to_dict(),
            "transition": transition,
            "accuracy":   round(accuracy, 1),
        }

    def should_show_hint(self, user_id: str) -> bool:
        state = self.get_state(user_id)
        return state.config()["hint"] != "none"

    def hint_mode(self, user_id: str) -> str:
        return self.get_state(user_id).config()["hint"]

    def reset(self, user_id: str):
        self._states.pop(user_id, None)


# ─────────────────────────────────────────────────────────────────────
# 4. SLOW MODE PROCESSOR
# ─────────────────────────────────────────────────────────────────────

class SlowModeProcessor:
    """
    Estimates recitation pace and provides pacing feedback.
    Based on: audio duration (ms) and word count.

    Typical Tarteel pace: 1–2 words/second
    Hadr (fast): 3–4 words/second
    Tahqiq (slow): 0.5–1 word/second
    """

    WORDS_PER_SEC_MIN  = 0.5   # slower → too slow
    WORDS_PER_SEC_NORM = 1.0   # normal
    WORDS_PER_SEC_MAX  = 3.5   # faster → too fast

    def analyze(
        self,
        word_count:    int,
        duration_ms:   int,
    ) -> dict:
        """
        Analyze recitation pace.

        Returns
        -------
        {
          "words_per_sec": 1.5,
          "pace":          "normal" | "too_slow" | "too_fast",
          "feedback":      "وتيرة التلاوة مناسبة"
        }
        """
        if duration_ms <= 0 or word_count <= 0:
            return {"words_per_sec": 0, "pace": "unknown", "feedback": ""}

        duration_sec   = duration_ms / 1000
        words_per_sec  = word_count / duration_sec

        if words_per_sec < self.WORDS_PER_SEC_MIN:
            pace     = "too_slow"
            feedback = "التلاوة بطيئة جداً — حاول التسريع قليلاً"
        elif words_per_sec > self.WORDS_PER_SEC_MAX:
            pace     = "too_fast"
            feedback = "التلاوة سريعة جداً — تمهل لضمان الصحة"
        else:
            pace     = "normal"
            feedback = "وتيرة التلاوة مناسبة"

        return {
            "words_per_sec": round(words_per_sec, 2),
            "pace":          pace,
            "feedback":      feedback,
        }


# ── singletons ────────────────────────────────────────────────────────
mistake_memory      = MistakeMemory()
voice_comparison    = VoiceComparison()
adaptive_difficulty = AdaptiveDifficulty()
slow_mode           = SlowModeProcessor()


# ─────────────────────────────────────────────────────────────────────
# DEMO
# ─────────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    print("Advanced Features Demo\n" + "="*60)

    # 1. Mistake memory
    mm = MistakeMemory()
    mm.record("user1", 1, 1, "العالمين", "العلمين", "pronunciation", 0.75)
    mm.record("user1", 1, 1, "نستعين",   "نستعن",   "pronunciation", 0.80)
    mm.record("user1", 1, 2, "العالمين", "العلمين", "pronunciation", 0.78)
    print("Mistake memory summary:", mm.get_summary("user1"))

    # 2. Voice comparison
    vc = VoiceComparison()
    r  = vc.compare("قال رب اشرح", "كال رب شرح")
    print(f"\nVoice comparison sim={r.similarity:.2f}: {r.feedback}")

    # 3. Adaptive difficulty
    ad = AdaptiveDifficulty()
    for score in [95, 92, 88, 40, 45]:
        res = ad.record_attempt("user1", score)
        print(f"  Score {score}% → level={res['level']} ({res['name']})"
              f"  transition={res['transition']}")

    # 4. Slow mode
    sm = SlowModeProcessor()
    for wc, dur in [(4, 3000), (4, 12000), (4, 1000)]:
        r = sm.analyze(wc, dur)
        print(f"  {wc} words / {dur}ms → {r['pace']}: {r['feedback']}")
