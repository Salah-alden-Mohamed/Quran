"""
=================================================================
WEBSOCKET SESSION MANAGER  (Phase 2 — Real-Time Recitation)
=================================================================
Manages stateful WebSocket sessions for live recitation:

  • Audio chunk accumulation (300 ms → 500 ms windows)
  • Partial STT + incremental comparison updates
  • Word-position tracking across chunks
  • Auto-advance (move to next ayah when current is complete)
  • Session timeout and cleanup
  • Sub-500 ms total pipeline (target: <350 ms per chunk)

Wire protocol (JSON):
  Client → Server:
    { "type": "start",  "surah": 1, "ayah": 1, "session_id": "..." }
    { "type": "audio_chunk", "data": "<base64 PCM16 16kHz>" }
    { "type": "text_chunk",  "text": "بسم الله" }   ← text mode (no mic)
    { "type": "hint" }
    { "type": "end" }

  Server → Client:
    { "type": "ready",    "ayah_text": "...", "total_words": 4 }
    { "type": "partial",  "words": [...], "current_pos": 2 }
    { "type": "result",   ...full ComparisonResultV2 dict... }
    { "type": "hint",     "word": "الرَّحِيمِ", "position": 4 }
    { "type": "error",    "message": "..." }
    { "type": "complete", "accuracy": 95.5, "next_ayah": 2 }
"""

import asyncio
import base64
import io
import json
import time
import uuid
from dataclasses import dataclass, field
from typing import Optional, List, Dict, Any

from fastapi import WebSocket

# ── internal ─────────────────────────────────────────────────────────
from core.quran_store  import quran_store
from core.engine_v2    import QuranComparisonEngineV2, engine_v2
from core.stt_corrector import stt_corrector
from core.cache        import cache


# ─────────────────────────────────────────────────────────────────────
# SESSION STATE
# ─────────────────────────────────────────────────────────────────────

@dataclass
class RecitationSession:
    session_id:     str
    surah_number:   int
    ayah_number:    int

    # ayah data (set on start)
    ayah_text:      str       = ""
    ayah_words:     List[str] = field(default_factory=list)   # Uthmani
    ayah_words_norm: List[str] = field(default_factory=list)  # normalised

    # accumulation
    accumulated_text: str     = ""
    chunk_count:      int     = 0
    last_update_ms:   float   = field(default_factory=lambda: time.time() * 1000)

    # tracking
    confirmed_up_to:  int     = 0    # last position confirmed correct
    total_words:      int     = 0

    # timing
    start_time:       float   = field(default_factory=time.time)
    processing_times: List[float] = field(default_factory=list)

    # audio buffer
    audio_chunks:     List[bytes] = field(default_factory=list)

    def add_text(self, text: str):
        self.accumulated_text = (self.accumulated_text + " " + text).strip()
        self.chunk_count += 1
        self.last_update_ms = time.time() * 1000

    def add_audio(self, data: bytes):
        self.audio_chunks.append(data)
        self.last_update_ms = time.time() * 1000

    @property
    def elapsed_ms(self) -> float:
        return (time.time() - self.start_time) * 1000

    @property
    def avg_processing_ms(self) -> float:
        if not self.processing_times:
            return 0.0
        return sum(self.processing_times) / len(self.processing_times)


# ─────────────────────────────────────────────────────────────────────
# WEBSOCKET SESSION MANAGER
# ─────────────────────────────────────────────────────────────────────

class WebSocketSessionManager:
    """
    Manages all active WebSocket sessions.
    One instance shared across the application (singleton).
    """

    def __init__(self, engine: QuranComparisonEngineV2):
        self._engine    = engine
        self._sessions: Dict[str, RecitationSession] = {}
        self._sockets:  Dict[str, WebSocket]         = {}

    # ── connection lifecycle ─────────────────────────────────────────

    async def connect(self, ws: WebSocket) -> str:
        await ws.accept()
        sid = str(uuid.uuid4())
        self._sockets[sid] = ws
        return sid

    async def disconnect(self, sid: str):
        self._sessions.pop(sid, None)
        self._sockets.pop(sid, None)

    # ── send helpers ─────────────────────────────────────────────────

    async def _send(self, sid: str, data: dict):
        ws = self._sockets.get(sid)
        if ws:
            try:
                await ws.send_text(json.dumps(data, ensure_ascii=False))
            except Exception:
                pass

    async def _send_error(self, sid: str, msg: str):
        await self._send(sid, {"type": "error", "message": msg})

    # ── message dispatcher ───────────────────────────────────────────

    async def handle(self, sid: str, raw: str):
        try:
            msg = json.loads(raw)
        except json.JSONDecodeError:
            await self._send_error(sid, "Invalid JSON")
            return

        mtype = msg.get("type", "")
        if mtype == "start":
            await self._on_start(sid, msg)
        elif mtype == "audio_chunk":
            await self._on_audio_chunk(sid, msg)
        elif mtype == "text_chunk":
            await self._on_text_chunk(sid, msg)
        elif mtype == "hint":
            await self._on_hint(sid)
        elif mtype == "end":
            await self._on_end(sid)
        elif mtype == "ping":
            await self._send(sid, {"type": "pong", "ts": time.time()})
        else:
            await self._send_error(sid, f"Unknown message type: {mtype}")

    # ── START ────────────────────────────────────────────────────────

    async def _on_start(self, sid: str, msg: dict):
        surah  = int(msg.get("surah", 1))
        ayah   = int(msg.get("ayah",  1))
        ext_sid = msg.get("session_id", sid)

        # load ayah
        ayah_data = quran_store.get_ayah(surah, ayah)
        if not ayah_data:
            await self._send_error(sid, f"Ayah {surah}:{ayah} not found")
            return

        words_uthmani = ayah_data.get("words", [])
        # Strip BOM from words if present
        words_uthmani = [w.lstrip('\ufeff') for w in words_uthmani]
        words_norm    = ayah_data.get("words_normalized", [])
        ayah_text     = ayah_data.get("text", "").lstrip('\ufeff')

        sess = RecitationSession(
            session_id      = ext_sid,
            surah_number    = surah,
            ayah_number     = ayah,
            ayah_text       = ayah_text,
            ayah_words      = words_uthmani,
            ayah_words_norm = words_norm,
            total_words     = len(words_norm),
        )
        self._sessions[sid] = sess

        await self._send(sid, {
            "type":        "ready",
            "surah":       surah,
            "ayah":        ayah,
            "ayah_text":   ayah_text,
            "words":       words_uthmani,
            "total_words": len(words_norm),
            "surah_name":  ayah_data.get("surah_name", ""),
        })

    # ── AUDIO CHUNK ──────────────────────────────────────────────────

    async def _on_audio_chunk(self, sid: str, msg: dict):
        sess = self._sessions.get(sid)
        if not sess:
            await self._send_error(sid, "No active session. Send 'start' first.")
            return

        # decode base64 audio
        raw_b64 = msg.get("data", "")
        if not raw_b64:
            return

        try:
            audio_bytes = base64.b64decode(raw_b64)
        except Exception:
            await self._send_error(sid, "Invalid base64 audio data")
            return

        sess.add_audio(audio_bytes)

        # Run STT on accumulated audio every ~500 ms
        now_ms = time.time() * 1000
        if (now_ms - sess.last_update_ms) < 300 and len(sess.audio_chunks) < 5:
            return   # wait for more data

        await self._process_audio_chunks(sid, sess)

    async def _process_audio_chunks(self, sid: str, sess: RecitationSession):
        """Run Whisper STT on buffered audio and emit partial result."""
        t0 = time.time()
        chunks = sess.audio_chunks[:]
        sess.audio_chunks.clear()

        if not chunks:
            return

        combined = b"".join(chunks)
        if len(combined) < 3200:   # < 100 ms of audio — skip
            return

        # STT (async in thread pool)
        try:
            # Build WAV wrapper for Whisper
            wav_bytes = _pcm_to_wav(combined)
            text = await asyncio.get_event_loop().run_in_executor(
                None, _run_stt_sync, wav_bytes, sess.ayah_words_norm
            )
        except Exception as e:
            # Fallback: emit partial with empty text
            text = ""

        if text:
            sess.add_text(text)

        await self._emit_partial(sid, sess)

        elapsed = (time.time() - t0) * 1000
        sess.processing_times.append(elapsed)

    # ── TEXT CHUNK ───────────────────────────────────────────────────

    async def _on_text_chunk(self, sid: str, msg: dict):
        """Text-mode: user types/pastes Arabic text incrementally."""
        sess = self._sessions.get(sid)
        if not sess:
            await self._send_error(sid, "No active session. Send 'start' first.")
            return

        text = msg.get("text", "").strip()
        if not text:
            return

        t0 = time.time()
        sess.add_text(text)
        await self._emit_partial(sid, sess)

        elapsed = (time.time() - t0) * 1000
        sess.processing_times.append(elapsed)

    # ── EMIT PARTIAL ─────────────────────────────────────────────────

    async def _emit_partial(self, sid: str, sess: RecitationSession):
        """Compute word-level partial result and send to client."""
        if not sess.accumulated_text:
            await self._send(sid, {
                "type":     "partial",
                "words":    [],
                "current_position": 0,
                "total_words": sess.total_words,
            })
            return

        # STT correction pass
        corrected = stt_corrector.correct(
            sess.accumulated_text,
            ref_words_normalised=sess.ayah_words_norm
        )
        hyp_words = corrected["words"]

        # Partial comparison (fast path)
        partial = self._engine.compare_partial(
            ayah_words_norm     = sess.ayah_words_norm,
            ayah_words_uthmani  = sess.ayah_words,
            partial_hyp_words   = hyp_words,
            surah_number        = sess.surah_number,
            ayah_number         = sess.ayah_number,
        )

        await self._send(sid, {
            "type":             "partial",
            "words":            partial["words"],
            "current_position": partial["current_position"],
            "total_words":      partial["total_words"],
            "corrected_text":   corrected["corrected"],
            "avg_latency_ms":   round(sess.avg_processing_ms, 1),
        })

    # ── HINT ─────────────────────────────────────────────────────────

    async def _on_hint(self, sid: str):
        sess = self._sessions.get(sid)
        if not sess:
            await self._send_error(sid, "No active session")
            return

        # find next uncompleted word
        corrected = stt_corrector.correct(
            sess.accumulated_text or "",
            ref_words_normalised=sess.ayah_words_norm
        )
        hyp_words = corrected["words"]
        next_pos  = len(hyp_words)
        if next_pos < len(sess.ayah_words):
            hint_word = sess.ayah_words[next_pos]
        elif sess.ayah_words:
            hint_word = sess.ayah_words[-1]
        else:
            hint_word = ""

        await self._send(sid, {
            "type":     "hint",
            "word":     hint_word,
            "position": next_pos + 1,
        })

    # ── END ──────────────────────────────────────────────────────────

    async def _on_end(self, sid: str):
        sess = self._sessions.get(sid)
        if not sess:
            await self._send_error(sid, "No active session")
            return

        t0 = time.time()

        # Final full comparison
        corrected = stt_corrector.correct(
            sess.accumulated_text or "",
            ref_words_normalised=sess.ayah_words_norm
        )

        result = self._engine.compare(
            ayah_text           = sess.ayah_text,
            user_text           = sess.accumulated_text,
            ayah_words_uthmani  = sess.ayah_words,
            ayah_words_norm     = sess.ayah_words_norm,
            surah_number        = sess.surah_number,
            ayah_number         = sess.ayah_number,
            corrected_text      = corrected["corrected"],
            processing_ms       = int((time.time() - t0) * 1000),
        )

        result_dict = result.to_dict()
        result_dict["type"]             = "result"
        result_dict["session_elapsed_ms"] = round(sess.elapsed_ms)
        result_dict["avg_chunk_latency_ms"] = round(sess.avg_processing_ms, 1)
        result_dict["corrected_text"]   = corrected["corrected"]
        result_dict["stt_changes"]      = corrected["changes"]

        await self._send(sid, result_dict)

        # completion
        next_ayah = sess.ayah_number + 1
        ayah_data = quran_store.get_surah(sess.surah_number)
        max_ayahs = ayah_data["numberOfAyahs"] if ayah_data else 286
        has_next  = next_ayah <= max_ayahs

        await self._send(sid, {
            "type":          "complete",
            "accuracy":      round(result.accuracy_score, 2),
            "word_accuracy": round(result.word_accuracy, 2),
            "has_next_ayah": has_next,
            "next_ayah":     next_ayah if has_next else None,
        })

        # clean up session
        del self._sessions[sid]

    # ── stats ─────────────────────────────────────────────────────────
    def active_count(self) -> int:
        return len(self._sessions)

    def stats(self) -> dict:
        return {
            "active_sessions": len(self._sessions),
            "connected_ws":    len(self._sockets),
        }


# ─────────────────────────────────────────────────────────────────────
# AUDIO HELPERS
# ─────────────────────────────────────────────────────────────────────

def _pcm_to_wav(pcm: bytes, sample_rate: int = 16000,
                channels: int = 1, bits: int = 16) -> bytes:
    """Wrap raw PCM16 bytes in a minimal WAV header for Whisper."""
    import struct
    byte_rate  = sample_rate * channels * bits // 8
    block_align = channels * bits // 8
    data_size  = len(pcm)
    chunk_size = 36 + data_size

    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF", chunk_size, b"WAVE",
        b"fmt ", 16, 1, channels,
        sample_rate, byte_rate, block_align, bits,
        b"data", data_size,
    )
    return header + pcm


def _run_stt_sync(wav_bytes: bytes, ref_words: Optional[list] = None) -> str:
    """
    Synchronous STT call — runs in executor to avoid blocking event loop.
    Uses faster-whisper if available, else falls back to no-op.
    """
    try:
        # Try faster-whisper (local, fast)
        from faster_whisper import WhisperModel
        # Load tiny model (best latency)
        model = WhisperModel("tiny", device="cpu", compute_type="int8")
        import io as _io
        audio_io = _io.BytesIO(wav_bytes)
        segments, _ = model.transcribe(audio_io, language="ar",
                                        beam_size=1, best_of=1,
                                        temperature=0.0)
        text = " ".join(s.text for s in segments).strip()
        return text
    except Exception:
        pass

    try:
        # Fallback: OpenAI Whisper API
        import openai, os, io as _io
        client = openai.OpenAI(api_key=os.getenv("OPENAI_API_KEY", ""))
        audio_file = _io.BytesIO(wav_bytes)
        audio_file.name = "audio.wav"
        resp = client.audio.transcriptions.create(
            model="whisper-1",
            file=audio_file,
            language="ar",
        )
        return resp.text.strip()
    except Exception:
        return ""


# ── singleton ────────────────────────────────────────────────────────
ws_manager = WebSocketSessionManager(engine_v2)
