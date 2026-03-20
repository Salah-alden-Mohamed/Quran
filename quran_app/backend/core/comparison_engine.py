"""
============================================================
QURAN TEXT COMPARISON ENGINE
============================================================
Core engine for comparing user recitation against actual Quran text.

Features:
- Arabic text normalization (removes tashkeel, normalizes letter forms)
- Word-level tokenization
- Levenshtein-based alignment (Smith-Waterman style)
- Correct / Wrong / Missing word detection
- Confidence scoring
- Smart hint generation

This is the most critical component of the system.
Do NOT modify Uthmani Quran text — only use normalized copies for comparison.
"""

import re
import unicodedata
from typing import List, Dict, Optional, Tuple
from dataclasses import dataclass, field
from enum import Enum
import Levenshtein


# ============================================================
# DATA MODELS
# ============================================================

class WordStatus(str, Enum):
    CORRECT = "correct"
    WRONG = "wrong"
    MISSING = "missing"
    EXTRA = "extra"


@dataclass
class WordResult:
    """Result for a single word comparison"""
    position: int           # 1-based position in ayah
    correct_word: str       # Original Quran word (Uthmani)
    correct_normalized: str # Normalized for comparison
    said_word: Optional[str] = None   # What user said (None if missing)
    status: WordStatus = WordStatus.MISSING
    similarity: float = 0.0  # 0.0 - 1.0
    phonetic_notes: List[str] = field(default_factory=list)


@dataclass
class ComparisonResult:
    """Full comparison result for one ayah recitation"""
    surah_number: int
    ayah_number: int
    ayah_text: str            # Original Uthmani text
    user_text: str            # Raw STT output
    
    words: List[WordResult] = field(default_factory=list)
    
    correct_positions: List[int] = field(default_factory=list)
    wrong_positions: List[int] = field(default_factory=list)
    missing_positions: List[int] = field(default_factory=list)
    extra_words: List[str] = field(default_factory=list)
    
    accuracy_score: float = 0.0    # 0.0 - 100.0
    word_accuracy: float = 0.0
    next_hint: str = ""             # Next word to help user
    next_hint_transliteration: str = ""
    
    total_words: int = 0
    correct_count: int = 0
    wrong_count: int = 0
    missing_count: int = 0
    
    def to_dict(self) -> Dict:
        return {
            "surah_number": self.surah_number,
            "ayah_number": self.ayah_number,
            "ayah_text": self.ayah_text,
            "user_text": self.user_text,
            "words": [
                {
                    "position": w.position,
                    "correct_word": w.correct_word,
                    "said_word": w.said_word,
                    "status": w.status.value,
                    "similarity": round(w.similarity, 4)
                }
                for w in self.words
            ],
            "correct": self.correct_positions,
            "wrong": [
                {
                    "position": w.position,
                    "correct": w.correct_word,
                    "said": w.said_word,
                    "similarity": round(w.similarity, 4)
                }
                for w in self.words if w.status == WordStatus.WRONG
            ],
            "missing": self.missing_positions,
            "extra": self.extra_words,
            "accuracy_score": round(self.accuracy_score, 2),
            "word_accuracy": round(self.word_accuracy, 2),
            "next_hint": self.next_hint,
            "total_words": self.total_words,
            "correct_count": self.correct_count,
            "wrong_count": self.wrong_count,
            "missing_count": self.missing_count,
        }


# ============================================================
# ARABIC TEXT NORMALIZER
# ============================================================

class ArabicNormalizer:
    """
    Normalizes Arabic text for comparison purposes.
    
    IMPORTANT: This is ONLY used for comparison — the original Uthmani
    text is NEVER modified and is always displayed as-is.
    """
    
    # Arabic diacritics (tashkeel) to remove
    TASHKEEL = re.compile(
        r'[\u0610-\u061A'   # Arabic extended A
        r'\u064B-\u065F'    # Tashkeel (fathatan, dammatan, kasratan, fatha, damma, kasra, shadda, sukun, etc.)
        r'\u0670'           # Superscript alef
        r'\u06D6-\u06DC'    # Arabic small letters
        r'\u06DF-\u06E4'    # Arabic signs
        r'\u06E7-\u06E8'    # Arabic signs
        r'\u06EA-\u06ED'    # Arabic marks
        r']'
    )
    
    # Tatweel (elongation character)
    TATWEEL = re.compile(r'\u0640')
    
    # Alef normalization — all forms → bare alef ا
    ALEF_FORMS = {
        '\u0622': '\u0627',  # آ → ا (Alef with madda)
        '\u0623': '\u0627',  # أ → ا (Alef with hamza above)
        '\u0625': '\u0627',  # إ → ا (Alef with hamza below)
        '\u0671': '\u0627',  # ٱ → ا (Alef wasla)
        '\u0673': '\u0627',  # ٳ → ا
        '\u0675': '\u0627',  # ٵ → ا
    }
    
    # Other letter normalizations
    LETTER_NORMS = {
        '\u0629': '\u0647',  # ة → ه (Ta marbuta → Ha)
        '\u0649': '\u064A',  # ى → ي (Alef maqsura → Ya)
        '\u06CC': '\u064A',  # ی → ي (Farsi Ya → Arabic Ya)
    }
    
    @classmethod
    def normalize(cls, text: str) -> str:
        """
        Full normalization pipeline for comparison.
        Returns lowercase normalized Arabic string.
        """
        if not text:
            return ""
        
        # 1. Remove tashkeel
        text = cls.TASHKEEL.sub('', text)
        
        # 2. Remove tatweel
        text = cls.TATWEEL.sub('', text)
        
        # 3. Normalize alef forms
        for variant, normalized in cls.ALEF_FORMS.items():
            text = text.replace(variant, normalized)
        
        # 4. Normalize letter variants
        for variant, normalized in cls.LETTER_NORMS.items():
            text = text.replace(variant, normalized)
        
        # 5. Remove non-Arabic characters (punctuation, ayah markers, etc.)
        # Keep Arabic letters and spaces only
        text = re.sub(r'[^\u0600-\u06FF\s]', '', text)
        
        # 6. Normalize whitespace
        text = ' '.join(text.split())
        
        return text.strip()
    
    @classmethod
    def normalize_word(cls, word: str) -> str:
        """Normalize a single word"""
        return cls.normalize(word)
    
    @classmethod
    def tokenize(cls, text: str) -> List[str]:
        """
        Tokenize Arabic text into words after normalization.
        Returns list of normalized words.
        """
        normalized = cls.normalize(text)
        if not normalized:
            return []
        return normalized.split()


# ============================================================
# LEVENSHTEIN WORD ALIGNER
# ============================================================

class WordAligner:
    """
    Aligns user's spoken words with reference ayah words
    using dynamic programming (similar to diff algorithm).
    
    Uses word-level Levenshtein to find optimal alignment
    between two sequences of Arabic words.
    """
    
    # Similarity threshold to consider a word "correct"
    CORRECT_THRESHOLD = 0.85
    # Similarity threshold to consider a word "wrong" (vs missing)
    WRONG_THRESHOLD = 0.40
    
    @staticmethod
    def word_similarity(word1: str, word2: str) -> float:
        """
        Calculate similarity between two normalized Arabic words.
        Returns value between 0.0 (completely different) and 1.0 (identical).
        """
        if word1 == word2:
            return 1.0
        if not word1 or not word2:
            return 0.0
        
        max_len = max(len(word1), len(word2))
        if max_len == 0:
            return 1.0
        
        distance = Levenshtein.distance(word1, word2)
        return 1.0 - (distance / max_len)
    
    @classmethod
    def align(
        cls,
        reference_words: List[str],   # Normalized ayah words
        hypothesis_words: List[str],  # Normalized user speech words
    ) -> List[Tuple[Optional[str], Optional[str]]]:
        """
        Align reference and hypothesis word sequences using
        dynamic programming (edit distance with alignment).
        
        Returns list of (reference_word, hypothesis_word) pairs where:
        - (word, word)    = match or substitution
        - (word, None)    = deletion (user missed this word)
        - (None, word)    = insertion (user said extra word)
        """
        n = len(reference_words)
        m = len(hypothesis_words)
        
        # Cost matrix
        # 0=match/sub, 1=delete(ref), 2=insert(hyp)
        INF = float('inf')
        
        # dp[i][j] = min cost to align ref[0:i] with hyp[0:j]
        dp = [[INF] * (m + 1) for _ in range(n + 1)]
        dp[0][0] = 0
        
        # Base cases
        for i in range(1, n + 1):
            dp[i][0] = i  # Delete all reference words
        for j in range(1, m + 1):
            dp[0][j] = j  # Insert all hypothesis words
        
        # Fill
        for i in range(1, n + 1):
            for j in range(1, m + 1):
                ref_w = reference_words[i - 1]
                hyp_w = hypothesis_words[j - 1]
                
                similarity = cls.word_similarity(ref_w, hyp_w)
                # Cost of substitution — lower cost for similar words
                sub_cost = 0 if similarity >= cls.CORRECT_THRESHOLD else (1 - similarity)
                
                dp[i][j] = min(
                    dp[i-1][j-1] + sub_cost,  # Match / Substitute
                    dp[i-1][j] + 1,             # Delete from reference
                    dp[i][j-1] + 1,             # Insert from hypothesis
                )
        
        # Traceback to find alignment
        alignment = []
        i, j = n, m
        
        while i > 0 or j > 0:
            if i > 0 and j > 0:
                ref_w = reference_words[i - 1]
                hyp_w = hypothesis_words[j - 1]
                similarity = cls.word_similarity(ref_w, hyp_w)
                sub_cost = 0 if similarity >= cls.CORRECT_THRESHOLD else (1 - similarity)
                
                if dp[i][j] == dp[i-1][j-1] + sub_cost:
                    alignment.append((ref_w, hyp_w))
                    i -= 1
                    j -= 1
                elif i > 0 and dp[i][j] == dp[i-1][j] + 1:
                    alignment.append((ref_w, None))  # Missing word
                    i -= 1
                else:
                    alignment.append((None, hyp_w))  # Extra word
                    j -= 1
            elif i > 0:
                alignment.append((reference_words[i - 1], None))
                i -= 1
            else:
                alignment.append((None, hypothesis_words[j - 1]))
                j -= 1
        
        alignment.reverse()
        return alignment


# ============================================================
# MAIN COMPARISON ENGINE
# ============================================================

class QuranComparisonEngine:
    """
    Main engine that orchestrates the full comparison pipeline:
    1. Normalize both texts
    2. Tokenize
    3. Align words
    4. Classify each word
    5. Generate structured result with hint
    """
    
    def __init__(self):
        self.normalizer = ArabicNormalizer()
        self.aligner = WordAligner()
    
    def compare(
        self,
        ayah_text: str,           # Uthmani Quran text (original)
        user_text: str,           # Raw Whisper STT output
        surah_number: int = 0,
        ayah_number: int = 0,
        ayah_words_uthmani: Optional[List[str]] = None,  # Original words for display
    ) -> ComparisonResult:
        """
        Main comparison function.
        
        Args:
            ayah_text: Original Uthmani Quran text (for display only)
            user_text: Whisper STT output
            surah_number: Surah number
            ayah_number: Ayah number
            ayah_words_uthmani: List of original words if pre-tokenized
        
        Returns:
            ComparisonResult with full word-level analysis
        """
        result = ComparisonResult(
            surah_number=surah_number,
            ayah_number=ayah_number,
            ayah_text=ayah_text,
            user_text=user_text,
        )
        
        # Step 1: Normalize both texts
        ayah_normalized = self.normalizer.normalize(ayah_text)
        user_normalized = self.normalizer.normalize(user_text)
        
        # Step 2: Tokenize
        ref_words_normalized = self.normalizer.tokenize(ayah_text)
        hyp_words_normalized = self.normalizer.tokenize(user_text)
        
        # Original Uthmani words for display
        if ayah_words_uthmani:
            ref_words_display = ayah_words_uthmani
        else:
            # Fallback: split original text by spaces
            ref_words_display = ayah_text.split()
        
        result.total_words = len(ref_words_normalized)
        
        if not ref_words_normalized:
            return result
        
        # Step 3: Align words
        alignment = self.aligner.align(ref_words_normalized, hyp_words_normalized)
        
        # Step 4: Build word results
        word_results: List[WordResult] = []
        ref_idx = 0  # Index into reference words
        
        for ref_norm, hyp_norm in alignment:
            if ref_norm is not None:
                # Get display form
                display_word = ref_words_display[ref_idx] if ref_idx < len(ref_words_display) else ref_norm
                position = ref_idx + 1
                
                if hyp_norm is None:
                    # MISSING — user didn't say this word
                    word_result = WordResult(
                        position=position,
                        correct_word=display_word,
                        correct_normalized=ref_norm,
                        said_word=None,
                        status=WordStatus.MISSING,
                        similarity=0.0,
                    )
                else:
                    similarity = self.aligner.word_similarity(ref_norm, hyp_norm)
                    
                    if similarity >= WordAligner.CORRECT_THRESHOLD:
                        status = WordStatus.CORRECT
                    elif similarity >= WordAligner.WRONG_THRESHOLD:
                        status = WordStatus.WRONG
                    else:
                        # Very low similarity — treat as missing if hypothesis word
                        # looks like it belongs to a different word
                        status = WordStatus.WRONG
                    
                    word_result = WordResult(
                        position=position,
                        correct_word=display_word,
                        correct_normalized=ref_norm,
                        said_word=hyp_norm,
                        status=status,
                        similarity=similarity,
                    )
                
                word_results.append(word_result)
                ref_idx += 1
            else:
                # EXTRA word — user said something not in ayah
                if hyp_norm:
                    result.extra_words.append(hyp_norm)
        
        result.words = word_results
        
        # Step 5: Aggregate results
        result.correct_positions = [w.position for w in word_results if w.status == WordStatus.CORRECT]
        result.wrong_positions = [w.position for w in word_results if w.status == WordStatus.WRONG]
        result.missing_positions = [w.position for w in word_results if w.status == WordStatus.MISSING]
        
        result.correct_count = len(result.correct_positions)
        result.wrong_count = len(result.wrong_positions)
        result.missing_count = len(result.missing_positions)
        
        # Step 6: Calculate accuracy
        if result.total_words > 0:
            result.word_accuracy = (result.correct_count / result.total_words) * 100
            # Weighted: wrong words get partial credit based on similarity
            partial_credit = sum(
                w.similarity for w in word_results if w.status == WordStatus.WRONG
            )
            result.accuracy_score = (
                (result.correct_count + partial_credit * 0.3) / result.total_words
            ) * 100
            result.accuracy_score = min(100.0, result.accuracy_score)
        
        # Step 7: Generate hint — next uncorrected word
        result.next_hint = self._get_next_hint(word_results, ref_words_display)
        
        return result
    
    def _get_next_hint(
        self,
        word_results: List[WordResult],
        ref_words_display: List[str],
    ) -> str:
        """
        Smart hint generation:
        Returns the next word the user needs to recite correctly.
        Priority: first wrong word → first missing word → next word after last correct
        """
        # Find first wrong word
        for w in word_results:
            if w.status == WordStatus.WRONG:
                return w.correct_word
        
        # Find first missing word
        for w in word_results:
            if w.status == WordStatus.MISSING:
                return w.correct_word
        
        # All correct — return empty (completed!)
        return ""
    
    def get_feedback_message(self, result: ComparisonResult) -> str:
        """
        Generate human-readable feedback message based on result.
        Returns Arabic feedback message.
        """
        score = result.accuracy_score
        
        if score == 100:
            return "ممتاز! أحسنت، الآية صحيحة تماماً ✅"
        elif score >= 80:
            return f"جيد جداً! دقة {score:.0f}%. أصلح الكلمات الخاطئة."
        elif score >= 60:
            return f"جيد. دقة {score:.0f}%. تحتاج إلى مزيد من التدريب."
        elif score >= 40:
            return f"تحتاج تحسين. دقة {score:.0f}%. راجع الآية مرة أخرى."
        else:
            return f"حاول مجدداً. دقة {score:.0f}%. استمع للتلاوة أولاً."
    
    def compare_batch(
        self,
        ayahs: List[Dict],
        user_texts: List[str],
    ) -> List[ComparisonResult]:
        """Compare multiple ayahs in batch (for full page recitation)"""
        results = []
        for ayah, user_text in zip(ayahs, user_texts):
            result = self.compare(
                ayah_text=ayah.get("text_uthmani", ""),
                user_text=user_text,
                surah_number=ayah.get("surah_number", 0),
                ayah_number=ayah.get("ayah_number", 0),
            )
            results.append(result)
        return results


# ============================================================
# TEST & DEMO
# ============================================================

def demo():
    """Demonstrates the comparison engine with Al-Fatiha examples"""
    engine = QuranComparisonEngine()
    
    print("=" * 60)
    print("QURAN COMPARISON ENGINE — DEMO")
    print("=" * 60)
    
    # Test Case 1: Good recitation
    test_cases = [
        {
            "name": "Good Recitation",
            "ayah": "بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ",
            "user": "بسم الله الرحمن الرحيم",
            "expected": "All correct (normalized)"
        },
        {
            "name": "Wrong Word",
            "ayah": "الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ",
            "user": "الحمد لله رب العلمين",
            "expected": "عَالَمِينَ → علمين (wrong)"
        },
        {
            "name": "Missing Words",
            "ayah": "الرَّحْمَنِ الرَّحِيمِ",
            "user": "الرحمن",
            "expected": "الرحيم missing"
        },
        {
            "name": "Multiple Mistakes",
            "ayah": "إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ",
            "user": "اياك نعبد واياك نستعن",
            "expected": "نستعين → نستعن (wrong)"
        },
        {
            "name": "Empty Response",
            "ayah": "اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ",
            "user": "",
            "expected": "All missing"
        }
    ]
    
    for tc in test_cases:
        print(f"\n{'─' * 60}")
        print(f"Test: {tc['name']}")
        print(f"Expected: {tc['expected']}")
        print(f"Ayah:  {tc['ayah']}")
        print(f"User:  {tc['user']}")
        
        result = engine.compare(
            ayah_text=tc['ayah'],
            user_text=tc['user'],
            surah_number=1,
            ayah_number=1,
        )
        
        print(f"\nResults:")
        print(f"  Accuracy:  {result.accuracy_score:.1f}%")
        print(f"  Correct:   {result.correct_count}/{result.total_words} words at positions {result.correct_positions}")
        print(f"  Wrong:     {result.wrong_count} words at positions {result.wrong_positions}")
        print(f"  Missing:   {result.missing_count} words at positions {result.missing_positions}")
        print(f"  Next Hint: {result.next_hint or '(completed!)'}")
        print(f"  Feedback:  {engine.get_feedback_message(result)}")
        
        print("\n  Word-level breakdown:")
        for w in result.words:
            status_icon = {"correct": "✅", "wrong": "❌", "missing": "⬜", "extra": "➕"}[w.status.value]
            said = f" → said: '{w.said_word}'" if w.said_word and w.status != WordStatus.CORRECT else ""
            print(f"    {status_icon} [{w.position}] {w.correct_word}{said} (sim: {w.similarity:.2f})")
    
    print(f"\n{'=' * 60}")
    print("Engine demo complete.")


if __name__ == "__main__":
    demo()
