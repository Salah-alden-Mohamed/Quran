"""
Quran Data Service
Loads and caches Quran data from the Quran.com API (alquran.cloud)
Provides full Quran text with words for the comparison engine
"""
import json
import os
import asyncio
import aiofiles
import httpx
from typing import Dict, List, Optional
from pathlib import Path

CACHE_DIR = Path(__file__).parent.parent / "data" / "cache"
CACHE_DIR.mkdir(parents=True, exist_ok=True)

# Al-Quran Cloud API — free, no auth needed
ALQURAN_API = "https://api.alquran.cloud/v1"

# Quran text built-in for Al-Fatiha + sample data (fallback / offline)
FATIHA_DATA = {
    1: {
        "number": 1,
        "name": "الفاتحة",
        "englishName": "Al-Fatiha",
        "numberOfAyahs": 7,
        "revelationType": "Meccan"
    }
}

# Complete Al-Fatiha with tashkeel (Uthmani)
FATIHA_AYAHS = [
    {"number": 1, "text": "بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ", "words": ["بِسْمِ", "اللَّهِ", "الرَّحْمَنِ", "الرَّحِيمِ"]},
    {"number": 2, "text": "الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ", "words": ["الْحَمْدُ", "لِلَّهِ", "رَبِّ", "الْعَالَمِينَ"]},
    {"number": 3, "text": "الرَّحْمَنِ الرَّحِيمِ", "words": ["الرَّحْمَنِ", "الرَّحِيمِ"]},
    {"number": 4, "text": "مَالِكِ يَوْمِ الدِّينِ", "words": ["مَالِكِ", "يَوْمِ", "الدِّينِ"]},
    {"number": 5, "text": "إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ", "words": ["إِيَّاكَ", "نَعْبُدُ", "وَإِيَّاكَ", "نَسْتَعِينُ"]},
    {"number": 6, "text": "اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ", "words": ["اهْدِنَا", "الصِّرَاطَ", "الْمُسْتَقِيمَ"]},
    {"number": 7, "text": "صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ", "words": ["صِرَاطَ", "الَّذِينَ", "أَنْعَمْتَ", "عَلَيْهِمْ", "غَيْرِ", "الْمَغْضُوبِ", "عَلَيْهِمْ", "وَلَا", "الضَّالِّينَ"]},
]


class QuranDataService:
    """
    Service for fetching and caching Quran data.
    Uses alquran.cloud API with local file caching.
    Falls back to built-in data if API unavailable.
    """
    
    def __init__(self):
        self._surah_cache: Dict[int, Dict] = {}
        self._ayah_cache: Dict[str, Dict] = {}  # key: "surah:ayah"
    
    async def get_surah_list(self) -> List[Dict]:
        """Get list of all 114 surahs"""
        cache_file = CACHE_DIR / "surah_list.json"
        
        if cache_file.exists():
            async with aiofiles.open(cache_file, 'r', encoding='utf-8') as f:
                return json.loads(await f.read())
        
        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                resp = await client.get(f"{ALQURAN_API}/surah")
                if resp.status_code == 200:
                    data = resp.json()
                    surahs = data.get("data", [])
                    async with aiofiles.open(cache_file, 'w', encoding='utf-8') as f:
                        await f.write(json.dumps(surahs, ensure_ascii=False, indent=2))
                    return surahs
        except Exception as e:
            pass
        
        # Fallback minimal data
        return self._get_fallback_surah_list()
    
    async def get_surah(self, surah_number: int) -> Optional[Dict]:
        """Get full surah with all ayahs (Uthmani text)"""
        if surah_number in self._surah_cache:
            return self._surah_cache[surah_number]
        
        cache_file = CACHE_DIR / f"surah_{surah_number}.json"
        
        if cache_file.exists():
            async with aiofiles.open(cache_file, 'r', encoding='utf-8') as f:
                data = json.loads(await f.read())
                self._surah_cache[surah_number] = data
                return data
        
        try:
            async with httpx.AsyncClient(timeout=15.0) as client:
                # Get Uthmani text
                resp = await client.get(f"{ALQURAN_API}/surah/{surah_number}/quran-uthmani")
                if resp.status_code == 200:
                    data = resp.json().get("data", {})
                    
                    # Process ayahs
                    processed_ayahs = []
                    for ayah in data.get("ayahs", []):
                        processed_ayahs.append({
                            "number": ayah["numberInSurah"],
                            "text": ayah["text"],
                            "words": ayah["text"].split(),
                            "juz": ayah.get("juz", 1),
                            "page": ayah.get("page", 1),
                        })
                    
                    surah_data = {
                        "number": data.get("number"),
                        "name": data.get("name"),
                        "englishName": data.get("englishName"),
                        "numberOfAyahs": data.get("numberOfAyahs"),
                        "revelationType": data.get("revelationType"),
                        "ayahs": processed_ayahs,
                    }
                    
                    async with aiofiles.open(cache_file, 'w', encoding='utf-8') as f:
                        await f.write(json.dumps(surah_data, ensure_ascii=False, indent=2))
                    
                    self._surah_cache[surah_number] = surah_data
                    return surah_data
        except Exception as e:
            pass
        
        # Fallback for surah 1
        if surah_number == 1:
            return self._get_fatiha_fallback()
        
        return None
    
    async def get_ayah(self, surah_number: int, ayah_number: int) -> Optional[Dict]:
        """Get a specific ayah"""
        cache_key = f"{surah_number}:{ayah_number}"
        
        if cache_key in self._ayah_cache:
            return self._ayah_cache[cache_key]
        
        surah = await self.get_surah(surah_number)
        if not surah:
            return None
        
        for ayah in surah.get("ayahs", []):
            if ayah["number"] == ayah_number:
                ayah_data = {
                    **ayah,
                    "surah_number": surah_number,
                    "surah_name": surah.get("name"),
                }
                self._ayah_cache[cache_key] = ayah_data
                return ayah_data
        
        return None
    
    async def get_page(self, page_number: int) -> List[Dict]:
        """Get all ayahs on a specific Quran page (1-604)"""
        cache_file = CACHE_DIR / f"page_{page_number}.json"
        
        if cache_file.exists():
            async with aiofiles.open(cache_file, 'r', encoding='utf-8') as f:
                return json.loads(await f.read())
        
        try:
            async with httpx.AsyncClient(timeout=15.0) as client:
                resp = await client.get(f"{ALQURAN_API}/page/{page_number}/quran-uthmani")
                if resp.status_code == 200:
                    ayahs = resp.json().get("data", {}).get("ayahs", [])
                    processed = [
                        {
                            "surah_number": a["surah"]["number"],
                            "ayah_number": a["numberInSurah"],
                            "text": a["text"],
                            "words": a["text"].split(),
                            "page": page_number,
                        }
                        for a in ayahs
                    ]
                    async with aiofiles.open(cache_file, 'w', encoding='utf-8') as f:
                        await f.write(json.dumps(processed, ensure_ascii=False, indent=2))
                    return processed
        except Exception:
            pass
        
        return []
    
    def _get_fatiha_fallback(self) -> Dict:
        return {
            "number": 1,
            "name": "الفاتحة",
            "englishName": "Al-Fatiha",
            "numberOfAyahs": 7,
            "revelationType": "Meccan",
            "ayahs": FATIHA_AYAHS
        }
    
    def _get_fallback_surah_list(self) -> List[Dict]:
        """Minimal surah metadata"""
        return [
            {"number": 1, "name": "الفاتحة", "englishName": "Al-Fatiha", "numberOfAyahs": 7, "revelationType": "Meccan"},
            {"number": 2, "name": "البقرة", "englishName": "Al-Baqara", "numberOfAyahs": 286, "revelationType": "Medinan"},
            {"number": 3, "name": "آل عمران", "englishName": "Aal-e-Imran", "numberOfAyahs": 200, "revelationType": "Medinan"},
            # ... continues to 114
        ]


# Singleton
quran_service = QuranDataService()
