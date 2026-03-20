"""
=================================================================
TAJWEED RULES ENGINE  —  tajweed_rules_engine.py
=================================================================
Detects Tajweed rules in Uthmani Arabic text at word level.

Rules implemented:
  1. Idgham    — Noon Sakinah / Tanwin + ي ن م و ل ر
  2. Ikhfa     — Noon Sakinah / Tanwin + 15 specific letters
  3. Iqlab     — Noon Sakinah / Tanwin + ب
  4. Izhar     — Noon Sakinah / Tanwin + throat letters (ء ه ع ح غ خ)
  5. Ghunna    — Shadda on م or ن
  6. Qalqalah  — ق ط ب ج د with sukun or at waqf
  7. Madd      — Long vowels (A, ii, uu extensions)
  8. Lam Shams — ال + sun letters → assimilation

Output per-word:
  {
    "word":       "إِيَّاكَ",
    "rules":      [{"rule": "ghunna", "description": "شدة على الياء"}],
    "has_error":  false   ← set by caller based on recitation
  }

Full-text output:
  {
    "words":        [ ...per-word dicts... ],
    "rule_counts":  {"idgham": 2, "madd": 4, ...},
    "all_rules":    ["idgham", "madd", ...]   ← unique list
  }
"""

import re
from dataclasses import dataclass, field
from typing import List, Dict, Optional, Tuple

# ─────────────────────────────────────────────────────────────────────
# RULE DEFINITIONS
# ─────────────────────────────────────────────────────────────────────

TAJWEED_RULES = {
    "idgham":    "إدغام — النون الساكنة / التنوين مع حروف يرملون",
    "idgham_bi_ghunna": "إدغام بغنة — مع ي ن م و",
    "idgham_bila_ghunna": "إدغام بلا غنة — مع ل ر",
    "ikhfa":     "إخفاء — النون الساكنة / التنوين مع 15 حرفاً",
    "iqlab":     "إقلاب — النون الساكنة / التنوين + باء",
    "izhar":     "إظهار حلقي — مع حروف الحلق",
    "ghunna":    "غنة — شدة على الميم أو النون",
    "qalqalah":  "قلقلة — حروف قطب جد ساكنة",
    "madd":      "مد — مد طبيعي أو فرعي",
    "lam_shams": "لام شمسية — الإدغام في حروف الشمس",
    "lam_qamar": "لام قمرية — الإظهار في حروف القمر",
    "meem_sakt": "ميم ساكنة — إخفاء شفوي",
}

# Idgham letters
IDGHAM_BI_GHUNNA    = set("ينمو")
IDGHAM_BILA_GHUNNA  = set("لر")
IDGHAM_ALL          = IDGHAM_BI_GHUNNA | IDGHAM_BILA_GHUNNA

# Ikhfa letters (15)
IKHFA_LETTERS = set("تثجدذزسشصضطظفقك")

# Iqlab
IQLAB_LETTER = "ب"

# Izhar (throat letters)
IZHAR_LETTERS = set("ءهعحغخ")

# Qalqalah
QALQALAH_LETTERS = set("قطبجد")

# Sun letters (lam shams)
SUN_LETTERS  = set("تثدذرزسشصضطظلن")
MOON_LETTERS = set("ابجحخعغفقكمهوي")

# Arabic diacritics
SUKUN       = "\u0652"
SHADDA      = "\u0651"
FATHATAN    = "\u064B"
DAMMATAN    = "\u064C"
KASRATAN    = "\u064D"
TANWIN      = {FATHATAN, DAMMATAN, KASRATAN}
FATHA       = "\u064E"
DAMMA       = "\u064F"
KASRA       = "\u0650"
SUPERSCRIPT_ALEF = "\u0670"
SMALL_HIGH_YA    = "\u06E4"   # ۤ used for madd
SMALL_WAW        = "\u06E5"   # ۥ
SMALL_YA         = "\u06E6"   # ۦ

# Long vowel detection
LONG_ALEF   = re.compile(r"[\u0627\u0671\u0622\u0623\u0625]")   # ا / ٱ / آ / أ / إ
LONG_WAW    = re.compile(r"\u0648")                              # و
LONG_YA     = re.compile(r"\u064A")                              # ي


# ─────────────────────────────────────────────────────────────────────
# DATA MODELS
# ─────────────────────────────────────────────────────────────────────

@dataclass
class TajweedRule:
    rule:        str          # rule key (see TAJWEED_RULES)
    description: str          # Arabic description
    position:    int = 0      # char position in word where rule applies
    detail:      str = ""     # optional extra detail

    def to_dict(self) -> dict:
        return {
            "rule":        self.rule,
            "description": self.description,
            "position":    self.position,
            "detail":      self.detail,
        }


@dataclass
class WordTajweed:
    word:     str
    position: int                               # 1-based word index in ayah
    rules:    List[TajweedRule] = field(default_factory=list)
    has_error: bool = False                     # set externally

    def to_dict(self) -> dict:
        return {
            "word":      self.word,
            "position":  self.position,
            "rules":     [r.to_dict() for r in self.rules],
            "has_error": self.has_error,
        }


@dataclass
class AyahTajweed:
    ayah_text:   str
    words:       List[WordTajweed] = field(default_factory=list)
    rule_counts: Dict[str, int]    = field(default_factory=dict)
    all_rules:   List[str]         = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "ayah_text":  self.ayah_text,
            "words":      [w.to_dict() for w in self.words],
            "rule_counts": self.rule_counts,
            "all_rules":   self.all_rules,
        }


# ─────────────────────────────────────────────────────────────────────
# TAJWEED RULES ENGINE
# ─────────────────────────────────────────────────────────────────────

class TajweedRulesEngine:
    """
    Detects Tajweed rules in Uthmani Arabic text.

    Works on the ORIGINAL Uthmani text (with full diacritics).
    The normalized/phoneme layer is separate — this engine
    reads the actual harakat to detect rules accurately.
    """

    # ── public entry points ──────────────────────────────────────────

    def analyze_ayah(self, ayah_text: str) -> AyahTajweed:
        """
        Analyze full ayah text and return AyahTajweed with
        per-word rule annotations.
        """
        words    = ayah_text.split()
        result   = AyahTajweed(ayah_text=ayah_text)
        all_keys: Dict[str, int] = {}

        for i, word in enumerate(words):
            next_word = words[i + 1] if i + 1 < len(words) else None
            wt = self._analyze_word(word, i + 1, next_word)
            result.words.append(wt)
            for r in wt.rules:
                all_keys[r.rule] = all_keys.get(r.rule, 0) + 1

        result.rule_counts = all_keys
        result.all_rules   = list(all_keys.keys())
        return result

    def analyze_word(self, word: str, next_word: Optional[str] = None,
                     position: int = 1) -> WordTajweed:
        return self._analyze_word(word, position, next_word)

    def get_word_rules(self, word: str,
                       next_word: Optional[str] = None) -> List[str]:
        """Return list of rule keys for a word."""
        wt = self._analyze_word(word, 1, next_word)
        return [r.rule for r in wt.rules]

    # ── core analyzer ────────────────────────────────────────────────

    def _analyze_word(self, word: str, position: int,
                      next_word: Optional[str]) -> WordTajweed:
        wt    = WordTajweed(word=word, position=position)
        rules = wt.rules

        # Check each rule
        rules.extend(self._check_ghunna(word))
        rules.extend(self._check_qalqalah(word))
        rules.extend(self._check_madd(word))
        rules.extend(self._check_lam_shams(word))
        if next_word:
            rules.extend(self._check_noon_rules(word, next_word))
        rules.extend(self._check_meem_sakt(word, next_word))

        # De-duplicate by rule key
        seen   = set()
        unique = []
        for r in rules:
            if r.rule not in seen:
                seen.add(r.rule)
                unique.append(r)
        wt.rules = unique
        return wt

    # ── individual rule checkers ──────────────────────────────────────

    def _check_ghunna(self, word: str) -> List[TajweedRule]:
        """Shadda on ن or م → Ghunna."""
        rules = []
        for i, ch in enumerate(word):
            if ch in "نم":
                # Check if next char is shadda
                if i + 1 < len(word) and word[i + 1] == SHADDA:
                    rules.append(TajweedRule(
                        rule="ghunna",
                        description=TAJWEED_RULES["ghunna"],
                        position=i,
                        detail=f"شدة على «{ch}»",
                    ))
        return rules

    def _check_qalqalah(self, word: str) -> List[TajweedRule]:
        """Qalqalah letters with sukun (or at end of word/ayah)."""
        rules = []
        for i, ch in enumerate(word):
            if ch in QALQALAH_LETTERS:
                has_sukun = (i + 1 < len(word) and word[i + 1] == SUKUN)
                # Also trigger at word end if followed by nothing (waqf)
                at_end    = (i == len(word) - 1)
                if has_sukun or at_end:
                    rules.append(TajweedRule(
                        rule="qalqalah",
                        description=TAJWEED_RULES["qalqalah"],
                        position=i,
                        detail=f"قلقلة على «{ch}»",
                    ))
        return rules

    def _check_madd(self, word: str) -> List[TajweedRule]:
        """Detect long vowels (madd)."""
        rules = []
        i = 0
        while i < len(word):
            ch = word[i]
            # Alef after fatha = madd tabi'i
            if ch in "اٰ" and i > 0:
                prev = word[i - 1]
                if prev not in (SUKUN, SHADDA, FATHA, DAMMA, KASRA,
                                FATHATAN, DAMMATAN, KASRATAN):
                    # Check if previous BASE letter has fatha implicitly
                    # (common in Uthmani text — alef after consonant)
                    rules.append(TajweedRule(
                        rule="madd",
                        description=TAJWEED_RULES["madd"],
                        position=i,
                        detail="مد بالألف",
                    ))
            # Waw with sukun after damma
            elif ch == "و" and i + 1 < len(word) and word[i + 1] == SUKUN:
                rules.append(TajweedRule(
                    rule="madd",
                    description=TAJWEED_RULES["madd"],
                    position=i,
                    detail="مد بالواو",
                ))
            # Ya with sukun after kasra
            elif ch == "ي" and i + 1 < len(word) and word[i + 1] == SUKUN:
                rules.append(TajweedRule(
                    rule="madd",
                    description=TAJWEED_RULES["madd"],
                    position=i,
                    detail="مد بالياء",
                ))
            # Superscript alef (ٰ) = madd
            elif ch == SUPERSCRIPT_ALEF:
                rules.append(TajweedRule(
                    rule="madd",
                    description=TAJWEED_RULES["madd"],
                    position=i,
                    detail="مد الألف العلوية",
                ))
            i += 1

        # Limit: report at most once per word (not to flood)
        if rules:
            return [rules[0]]
        return []

    def _check_lam_shams(self, word: str) -> List[TajweedRule]:
        """
        لام شمسية: word starts with ال and next letter is a sun letter.
        """
        # Strip initial hamzat al-wasl
        stripped = word.lstrip("\u0671\u0627\u0623\u0625\u0622")
        if len(stripped) < 2:
            return []

        # Look for ال pattern
        match = re.match(r"^[\u0671\u0627][\u0644](.)", word)
        if not match:
            return []

        next_letter = match.group(1)
        if next_letter in SUN_LETTERS:
            return [TajweedRule(
                rule="lam_shams",
                description=TAJWEED_RULES["lam_shams"],
                position=1,
                detail=f"اللام الشمسية مع «{next_letter}»",
            )]
        elif next_letter in MOON_LETTERS:
            return [TajweedRule(
                rule="lam_qamar",
                description=TAJWEED_RULES["lam_qamar"],
                position=1,
                detail=f"اللام القمرية مع «{next_letter}»",
            )]
        return []

    def _check_noon_rules(self, word: str, next_word: str) -> List[TajweedRule]:
        """
        Check noon sakinah and tanwin rules at word boundary.
        Looks at the END of current word and BEGINNING of next word.
        """
        rules = []
        if not word or not next_word:
            return rules

        # Get last Arabic letter (base) and its diacritic
        last_letter, last_diacritic = self._last_base_with_diacritic(word)

        has_noon_sakin = (
            last_letter == "ن" and
            (last_diacritic == SUKUN or not last_diacritic)
        )
        has_tanwin = last_diacritic in TANWIN

        if not has_noon_sakin and not has_tanwin:
            return rules

        # First base letter of next word
        first_letter = self._first_base(next_word)
        if not first_letter:
            return rules

        trigger = "النون الساكنة" if has_noon_sakin else "التنوين"

        if first_letter in IZHAR_LETTERS:
            rules.append(TajweedRule(
                rule="izhar",
                description=TAJWEED_RULES["izhar"],
                detail=f"إظهار {trigger} مع «{first_letter}»",
            ))
        elif first_letter == IQLAB_LETTER:
            rules.append(TajweedRule(
                rule="iqlab",
                description=TAJWEED_RULES["iqlab"],
                detail=f"إقلاب {trigger} مع الباء",
            ))
        elif first_letter in IDGHAM_BI_GHUNNA:
            rules.append(TajweedRule(
                rule="idgham_bi_ghunna",
                description=TAJWEED_RULES["idgham_bi_ghunna"],
                detail=f"إدغام بغنة {trigger} مع «{first_letter}»",
            ))
        elif first_letter in IDGHAM_BILA_GHUNNA:
            rules.append(TajweedRule(
                rule="idgham_bila_ghunna",
                description=TAJWEED_RULES["idgham_bila_ghunna"],
                detail=f"إدغام بلا غنة {trigger} مع «{first_letter}»",
            ))
        elif first_letter in IKHFA_LETTERS:
            rules.append(TajweedRule(
                rule="ikhfa",
                description=TAJWEED_RULES["ikhfa"],
                detail=f"إخفاء {trigger} مع «{first_letter}»",
            ))

        return rules

    def _check_meem_sakt(self, word: str,
                          next_word: Optional[str]) -> List[TajweedRule]:
        """Meem sakin (إخفاء شفوي) — ساكنة مع باء."""
        if not next_word:
            return []
        last_letter, last_diac = self._last_base_with_diacritic(word)
        if last_letter == "م" and (last_diac == SUKUN or not last_diac):
            first = self._first_base(next_word)
            if first == "ب":
                return [TajweedRule(
                    rule="meem_sakt",
                    description=TAJWEED_RULES["meem_sakt"],
                    detail="إخفاء شفوي: ميم ساكنة مع الباء",
                )]
        return []

    # ── helpers ───────────────────────────────────────────────────────

    def _last_base_with_diacritic(self, word: str) -> Tuple[str, str]:
        """Return (last_base_letter, its_diacritic_or_empty)."""
        DIACRITICS = set(
            "\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0670"
        )
        letters    = [(i, ch) for i, ch in enumerate(word)
                      if ch not in DIACRITICS and "\u0600" <= ch <= "\u06FF"]
        if not letters:
            return "", ""
        last_pos, last_ch = letters[-1]
        # Diacritic is the char immediately after
        diac = ""
        if last_pos + 1 < len(word) and word[last_pos + 1] in DIACRITICS:
            diac = word[last_pos + 1]
        return last_ch, diac

    def _first_base(self, word: str) -> str:
        """Return first base Arabic letter (skip hamzat al-wasl etc.)."""
        DIACRITICS = set(
            "\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0670"
        )
        for ch in word:
            if ch not in DIACRITICS and "\u0600" <= ch <= "\u06FF":
                if ch in "\u0671\u0627":   # alef wasla / bare alef
                    continue
                return ch
        return ""


# ── singleton ─────────────────────────────────────────────────────────
tajweed_engine = TajweedRulesEngine()


# ─────────────────────────────────────────────────────────────────────
# DEMO
# ─────────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    tests = [
        "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ",
        "ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ",
        "إِيَّاكَ نَعۡبُدُ وَإِيَّاكَ نَسۡتَعِينُ",
        "مَن يَعۡمَلۡ مِثۡقَالَ ذَرَّةٍ خَيۡرٗا يَرَهُۥ",
    ]
    eng = TajweedRulesEngine()
    print("Tajweed Rules Engine Demo\n" + "="*60)
    for text in tests:
        r = eng.analyze_ayah(text)
        print(f"\n  Ayah: {text}")
        print(f"  Rules found: {r.all_rules}")
        for w in r.words:
            if w.rules:
                for rule in w.rules:
                    print(f"    [{w.position}] «{w.word}» → {rule.detail}")
