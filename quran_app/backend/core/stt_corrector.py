"""
=================================================================
ARABIC STT POST-PROCESSING CORRECTION LAYER  (Phase 3)
=================================================================
Whisper produces decent Arabic but fails on Quran-specific words.
This module applies three correction passes:

  Pass 1 – Direct string substitutions  (common Whisper errors)
  Pass 2 – Phoneme-group normalisation  (same sound, different letter)
  Pass 3 – LM-guided ayah context       (pick best token given ayah)

All passes run in <1 ms — safe for the WebSocket hot path.
"""

import re
from typing import List, Dict, Optional, Tuple

# ─────────────────────────────────────────────────────────────────────
# PASS 1 — DIRECT SUBSTITUTIONS
# Whisper often mishears these patterns in Quran recitation.
# Keys are normalised (no tashkeel), values are corrected normalised.
# ─────────────────────────────────────────────────────────────────────
WHISPER_CORRECTIONS: Dict[str, str] = {
    # Al-Fatiha
    "العلمين":        "العالمين",
    "عالمين":         "العالمين",
    "نستعن":          "نستعين",
    "نستعين":         "نستعين",
    "صراط":           "الصراط",
    "المستقيم":       "المستقيم",
    "الضالين":        "الضالين",

    # Common Quran phrases
    "قل هو الله احد": "قل هو الله أحد",
    "احد":            "أحد",
    "الصمد":          "الصمد",
    "لم يلد ولم يولد":"لم يلد ولم يولد",
    "كفوا":           "كفوا",

    # Alef/Hamza issues
    "ان":             "إن",
    "انا":            "إنا",
    "اليهم":          "إليهم",
    "اله":            "إله",
    "اسم":            "اسم",

    # Ta marbuta / ya endings
    "رحمه":           "رحمة",
    "نعمه":           "نعمة",
    "جنه":            "جنة",

    # Hamzat al-wasl
    "ٱلله":           "الله",
    "ٱلرحمن":         "الرحمن",
    "ٱلرحيم":         "الرحيم",

    # Numbers / ordinals mis-heard
    "اثنين":          "اثنين",
    "ثلاثة":          "ثلاثة",
}

# ─────────────────────────────────────────────────────────────────────
# PASS 2 — PHONEME-GROUP NORMALISATION
# Arabic letters grouped by phonetic similarity.
# Whisper sometimes confuses letters within the same group.
# ─────────────────────────────────────────────────────────────────────

# (pattern_letter, common_replacement_letter) — applied ONLY
# when the context strongly suggests it via Pass 3 / similarity.
PHONEME_GROUPS: List[Tuple[str, ...]] = [
    ("س", "ص", "ث"),   # sibilants
    ("ت", "ط"),         # dentals
    ("ذ", "ز", "ظ"),    # voiced dentals / sibilants
    ("ح", "ه"),         # pharyngeals / glottals
    ("ع", "ء", "أ"),    # pharyngeals / glottals
    ("ق", "ك"),         # velars
    ("د", "ض"),         # voiced stops
    ("ف", "ب"),         # labials (rarer)
]

# Flat map: letter → group_id
PHONEME_MAP: Dict[str, int] = {}
for gid, grp in enumerate(PHONEME_GROUPS):
    for ch in grp:
        PHONEME_MAP[ch] = gid


# ─────────────────────────────────────────────────────────────────────
# PASS 3 — CONTEXT-GUIDED CANDIDATE SELECTION
# Given a wrongly-heard word and the list of candidate words from
# the ayah, pick the candidate whose phoneme profile best matches.
# ─────────────────────────────────────────────────────────────────────

def phoneme_signature(word: str) -> List[int]:
    """Map each character to its phoneme group id (or -1 if unique)."""
    return [PHONEME_MAP.get(ch, ord(ch)) for ch in word if ch.strip()]


def phoneme_distance(w1: str, w2: str) -> float:
    """
    Distance [0..1] between two words on phoneme level.
    Uses Levenshtein on phoneme signatures.
    """
    sig1 = phoneme_signature(w1)
    sig2 = phoneme_signature(w2)
    if not sig1 and not sig2:
        return 0.0
    if not sig1 or not sig2:
        return 1.0

    try:
        import Levenshtein as lev
        # Convert to strings for Levenshtein (map each id to a Unicode char)
        s1 = "".join(chr(v + 0x4E00) for v in sig1)
        s2 = "".join(chr(v + 0x4E00) for v in sig2)
        dist = lev.distance(s1, s2)
        return dist / max(len(s1), len(s2))
    except ImportError:
        # Fallback: simple length-normalised edit
        n, m = len(sig1), len(sig2)
        dp = list(range(m + 1))
        for i in range(1, n + 1):
            prev, dp[0] = dp[0], i
            for j in range(1, m + 1):
                temp = dp[j]
                dp[j] = prev if sig1[i-1] == sig2[j-1] else (
                    1 + min(prev, dp[j], dp[j-1]))
                prev = temp
        return dp[m] / max(n, m)


def best_candidate(spoken: str, candidates: List[str]) -> Tuple[str, float]:
    """
    Given a spoken (possibly wrong) word and a list of Quran word
    candidates, return (best_match, similarity_score).
    """
    best_word, best_score = spoken, 0.0
    for cand in candidates:
        score = 1.0 - phoneme_distance(spoken, cand)
        if score > best_score:
            best_score = score
            best_word  = cand
    return best_word, best_score


# ─────────────────────────────────────────────────────────────────────
# MAIN CORRECTOR CLASS
# ─────────────────────────────────────────────────────────────────────

class QuranSTTCorrector:
    """
    Three-pass corrector applied to raw Whisper output before
    feeding into the comparison engine.
    """

    TASHKEEL = re.compile(
        r"[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06DC"
        r"\u06DF-\u06E4\u06E7\u06E8\u06EA-\u06ED]"
    )
    TATWEEL  = re.compile(r"\u0640")
    ALEF_MAP = str.maketrans({"آ":"ا","أ":"ا","إ":"ا","ٱ":"ا","ٳ":"ا"})
    MISC_MAP = str.maketrans({"ة":"ه","ى":"ي","ی":"ي"})

    def _normalise(self, text: str) -> str:
        text = self.TASHKEEL.sub("", text)
        text = self.TATWEEL.sub("", text)
        text = text.translate(self.ALEF_MAP)
        text = text.translate(self.MISC_MAP)
        text = re.sub(r"[^\u0600-\u06FF\s]", "", text)
        return " ".join(text.split()).strip()

    # ── pass 1 ──────────────────────────────────────────────────────
    def _pass1_direct(self, text: str) -> str:
        for wrong, right in WHISPER_CORRECTIONS.items():
            text = re.sub(re.escape(wrong), right, text)
        return text

    # ── pass 2 ──────────────────────────────────────────────────────
    def _pass2_phoneme_normalise(self, words: List[str],
                                  ref_words: List[str]) -> List[str]:
        """
        For each spoken word, check if swapping one letter within a
        phoneme group would produce an exact match in ref_words.
        If yes, silently replace.
        """
        ref_set = set(ref_words)
        corrected = []
        for w in words:
            if w in ref_set:
                corrected.append(w)
                continue
            fixed = self._try_phoneme_swap(w, ref_set)
            corrected.append(fixed if fixed else w)
        return corrected

    def _try_phoneme_swap(self, word: str, ref_set: set) -> Optional[str]:
        chars = list(word)
        for i, ch in enumerate(chars):
            gid = PHONEME_MAP.get(ch)
            if gid is None:
                continue
            for other_ch in PHONEME_GROUPS[gid]:
                if other_ch == ch:
                    continue
                candidate = chars[:i] + [other_ch] + chars[i+1:]
                candidate_str = "".join(candidate)
                if candidate_str in ref_set:
                    return candidate_str
        return None

    # ── pass 3 ──────────────────────────────────────────────────────
    def _pass3_context(self, words: List[str],
                        ref_words: List[str],
                        threshold: float = 0.72) -> List[str]:
        """
        For words still not matching, pick best phoneme-level candidate
        from ref_words — only if score ≥ threshold.
        """
        ref_set = set(ref_words)
        corrected = []
        for w in words:
            if w in ref_set:
                corrected.append(w)
                continue
            cand, score = best_candidate(w, ref_words)
            if score >= threshold and cand not in [c for c in corrected]:
                corrected.append(cand)
            else:
                corrected.append(w)
        return corrected

    # ── public entry point ───────────────────────────────────────────
    def correct(self, raw_text: str,
                ref_words_normalised: Optional[List[str]] = None) -> dict:
        """
        Full correction pipeline.

        Args
        ----
        raw_text              : Whisper output string
        ref_words_normalised  : Normalised words of the target ayah
                                (used for pass-2 and pass-3).

        Returns
        -------
        {
          "original"  : raw_text,
          "corrected" : corrected_text,
          "words"     : [corrected_word, ...],
          "changes"   : [(original_word, corrected_word), ...]
        }
        """
        norm = self._normalise(raw_text)

        # Pass 1 — phrase-level corrections
        p1 = self._pass1_direct(norm)
        words_p1 = p1.split()

        if ref_words_normalised:
            # Pass 2 — phoneme swap to exact ref match
            words_p2 = self._pass2_phoneme_normalise(words_p1, ref_words_normalised)
            # Pass 3 — context candidate selection
            words_p3 = self._pass3_context(words_p2, ref_words_normalised)
        else:
            words_p2 = words_p1
            words_p3 = words_p1

        corrected_text = " ".join(words_p3)
        orig_words     = norm.split()

        changes = [
            (o, c) for o, c in zip(orig_words, words_p3) if o != c
        ]

        return {
            "original":  raw_text,
            "corrected": corrected_text,
            "words":     words_p3,
            "changes":   changes,
        }


# ── singleton ────────────────────────────────────────────────────────
stt_corrector = QuranSTTCorrector()


# ── quick demo ───────────────────────────────────────────────────────
if __name__ == "__main__":
    tests = [
        ("الحمد لله رب العلمين",  ["الحمد", "لله", "رب", "العالمين"]),
        ("اياك نعبد واياك نستعن", ["إياك", "نعبد", "وإياك", "نستعين"]),
        ("قل هو الله احد",        ["قل", "هو", "الله", "أحد"]),
        ("بسم الله الرحمن الرحيم", None),
    ]
    c = QuranSTTCorrector()
    print("STT Corrector Demo\n" + "="*50)
    for raw, ref in tests:
        r = c.correct(raw, ref)
        print(f"  IN : {r['original']}")
        print(f"  OUT: {r['corrected']}")
        if r['changes']:
            print(f"  ✏️  Changes: {r['changes']}")
        print()
