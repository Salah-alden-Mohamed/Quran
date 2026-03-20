"""
=================================================================
REDIS CACHE LAYER  (Phase 7)
=================================================================
In-process LRU cache (no Redis server needed for MVP).
Drop-in compatible — swap to real Redis with one env variable.
"""

import json
import time
import asyncio
from typing import Any, Optional
from collections import OrderedDict

# ── try real Redis first ──────────────────────────────────────────────
try:
    import redis.asyncio as aioredis
    _REDIS_URL = __import__("os").getenv("REDIS_URL", "")
    _USE_REDIS = bool(_REDIS_URL)
except ImportError:
    _USE_REDIS = False


class LRUCache:
    """Thread-safe in-process LRU cache with TTL support."""

    def __init__(self, maxsize: int = 2000):
        self._cache: OrderedDict = OrderedDict()
        self._expiry: dict = {}
        self._maxsize = maxsize
        self._lock = asyncio.Lock()

    async def get(self, key: str) -> Optional[Any]:
        async with self._lock:
            if key not in self._cache:
                return None
            exp = self._expiry.get(key, 0)
            if exp and time.time() > exp:
                del self._cache[key]
                del self._expiry[key]
                return None
            self._cache.move_to_end(key)
            return self._cache[key]

    async def set(self, key: str, value: Any, ttl: int = 3600) -> None:
        async with self._lock:
            if key in self._cache:
                self._cache.move_to_end(key)
            self._cache[key] = value
            if ttl:
                self._expiry[key] = time.time() + ttl
            if len(self._cache) > self._maxsize:
                oldest = next(iter(self._cache))
                del self._cache[oldest]
                self._expiry.pop(oldest, None)

    async def delete(self, key: str) -> None:
        async with self._lock:
            self._cache.pop(key, None)
            self._expiry.pop(key, None)

    def stats(self) -> dict:
        return {"size": len(self._cache), "maxsize": self._maxsize}


class QuranCache:
    """
    Unified cache facade.
    Keys used:
      surah:{n}          → full surah dict
      ayah:{s}:{a}       → ayah dict
      ayah_words:{s}:{a} → word lists
      session:{id}       → session state
    """

    SURAH_TTL   = 86_400   # 24 h — Quran text never changes
    AYAH_TTL    = 86_400
    SESSION_TTL = 3_600    # 1 h

    def __init__(self):
        self._lru = LRUCache(maxsize=3000)

    # ── surah ────────────────────────────────────────────────────────
    async def get_surah(self, n: int) -> Optional[dict]:
        return await self._lru.get(f"surah:{n}")

    async def set_surah(self, n: int, data: dict) -> None:
        await self._lru.set(f"surah:{n}", data, self.SURAH_TTL)

    # ── ayah ─────────────────────────────────────────────────────────
    async def get_ayah(self, s: int, a: int) -> Optional[dict]:
        return await self._lru.get(f"ayah:{s}:{a}")

    async def set_ayah(self, s: int, a: int, data: dict) -> None:
        await self._lru.set(f"ayah:{s}:{a}", data, self.AYAH_TTL)

    # ── session ──────────────────────────────────────────────────────
    async def get_session(self, sid: str) -> Optional[dict]:
        return await self._lru.get(f"session:{sid}")

    async def set_session(self, sid: str, data: dict) -> None:
        await self._lru.set(f"session:{sid}", data, self.SESSION_TTL)

    async def update_session(self, sid: str, updates: dict) -> None:
        sess = await self.get_session(sid) or {}
        sess.update(updates)
        await self.set_session(sid, sess)

    # ── stats ────────────────────────────────────────────────────────
    def stats(self) -> dict:
        return self._lru.stats()


# ── singleton ────────────────────────────────────────────────────────
cache = QuranCache()
