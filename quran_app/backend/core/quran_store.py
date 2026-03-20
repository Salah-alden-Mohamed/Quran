"""
QuranStore — ultra-fast in-process lookup for the full 114-surah dataset.

Loaded once at startup from the enriched JSON file.
All lookups are O(1) via pre-built dicts — no I/O on hot path.
"""

import json
from pathlib import Path
from typing import Dict, List, Optional, Tuple

_DATA_FILE = Path(__file__).parent.parent / "data" / "quran" / "quran_enriched.json"


class QuranStore:
    """Immutable, fully-indexed Quran data store."""

    def __init__(self):
        self._surahs: Dict[int, dict] = {}          # surah_num → surah_obj
        self._ayahs:  Dict[Tuple[int,int], dict] = {}  # (s,a) → ayah_obj
        self._loaded  = False

    # ── boot ──────────────────────────────────────────────────────────
    def load(self) -> None:
        if self._loaded:
            return
        raw = json.loads(_DATA_FILE.read_text(encoding="utf-8"))
        for surah in raw["surahs"]:
            sn = surah["number"]
            self._surahs[sn] = surah
            for ayah in surah["ayahs"]:
                an = ayah["number"]
                self._ayahs[(sn, an)] = {**ayah,
                                         "surah_number": sn,
                                         "surah_name":   surah["name"],
                                         "surah_en":     surah["englishName"],
                                         "surah_type":   surah["revelationType"]}
        self._loaded = True

    # ── public API ────────────────────────────────────────────────────
    @property
    def total_surahs(self) -> int:
        return len(self._surahs)

    @property
    def total_ayahs(self) -> int:
        return len(self._ayahs)

    def get_surah_list(self) -> List[dict]:
        return [
            {k: v for k, v in s.items() if k != "ayahs"}
            for s in self._surahs.values()
        ]

    def get_surah(self, n: int) -> Optional[dict]:
        return self._surahs.get(n)

    def get_ayah(self, surah: int, ayah: int) -> Optional[dict]:
        return self._ayahs.get((surah, ayah))

    def get_ayah_words(self, surah: int, ayah: int) -> List[str]:
        a = self._ayahs.get((surah, ayah))
        return a["words"] if a else []

    def get_ayah_words_normalized(self, surah: int, ayah: int) -> List[str]:
        a = self._ayahs.get((surah, ayah))
        return a.get("words_normalized", []) if a else []

    def get_page(self, page: int) -> List[dict]:
        return [a for a in self._ayahs.values() if a.get("page") == page]

    def search(self, q_norm: str, limit: int = 20) -> List[dict]:
        results = []
        for a in self._ayahs.values():
            if q_norm in a.get("text_normalized", ""):
                results.append(a)
                if len(results) >= limit:
                    break
        return results

    def verify(self) -> dict:
        assert self.total_surahs == 114,  f"Got {self.total_surahs} surahs"
        assert self.total_ayahs  == 6236, f"Got {self.total_ayahs} ayahs"
        return {"surahs": self.total_surahs, "ayahs": self.total_ayahs, "status": "ok"}


# ── singleton ────────────────────────────────────────────────────────
quran_store = QuranStore()
