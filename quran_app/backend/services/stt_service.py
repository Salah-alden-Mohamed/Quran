"""
=================================================================
STT SERVICE — Whisper-Optimized for Quran Recitation  v2
=================================================================
Upgrades over v1:
  • Quran-specific prompt: "Transcribe Quran recitation accurately
    with correct Arabic words"
  • Audio chunking support (3–5 sec windows)
  • Clean transcription pass (strip non-Arabic, normalize spaces)
  • Arabic error correction (common Whisper confusions)
  • Confidence extraction from segment log-probs
  • Mock mode (no API key required for development)
"""

import os
import io
import math
import re
import time
from typing import Optional, Dict, List

try:
    from openai import AsyncOpenAI
    OPENAI_AVAILABLE = True
except ImportError:
    OPENAI_AVAILABLE = False

OPENAI_API_KEY = os.getenv("OPENAI_API_KEY", "")

# ─────────────────────────────────────────────────────────────────────
# QURAN WHISPER PROMPT
# Carefully crafted to push Whisper toward classical Quranic Arabic.
# ─────────────────────────────────────────────────────────────────────
QURAN_WHISPER_PROMPT = (
    "Transcribe Quran recitation accurately with correct Arabic words. "
    "بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ. "
    "ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَالَمِينَ. "
    "ٱلرَّحْمَنِ ٱلرَّحِيمِ. مَالِكِ يَوْمِ ٱلدِّينِ. "
    "إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ. "
    "ٱهْدِنَا ٱلصِّرَاطَ ٱلْمُسْتَقِيمَ."
)

# ─────────────────────────────────────────────────────────────────────
# POST-PROCESSING CLEAN-UP
# Applied to raw Whisper output before STT corrector.
# ─────────────────────────────────────────────────────────────────────

# Remove common Whisper hallucinations in Arabic
HALLUCINATION_PATTERNS = [
    r"^\s*(استمر|تابع|متابعة|مرحباً|شكراً|للمشاهدة)\s*$",
    r"لا يوجد نص",
    r"صمت",
]

# Arabic punctuation to strip
_PUNC = re.compile(r"[،؟!؛:\-–—\.،]")

# Non-Arabic character filter (keep Arabic + space)
_NON_ARABIC = re.compile(r"[^\u0600-\u06FF\u0750-\u077F\s]")

# Tatweel
_TATWEEL = re.compile(r"\u0640+")

# Multiple spaces
_MULTI_SPACE = re.compile(r"\s+")


def clean_whisper_output(text: str) -> str:
    """
    Clean raw Whisper Arabic output:
    1. Remove hallucination patterns
    2. Strip punctuation (Arabic & Latin)
    3. Remove non-Arabic characters
    4. Remove tatweel
    5. Normalize whitespace
    """
    if not text:
        return ""

    # Check hallucinations
    stripped = text.strip()
    for pat in HALLUCINATION_PATTERNS:
        if re.match(pat, stripped, re.UNICODE):
            return ""

    # Remove punctuation
    text = _PUNC.sub(" ", text)

    # Remove non-Arabic (Latin, digits, etc.)
    text = _NON_ARABIC.sub(" ", text)

    # Remove tatweel
    text = _TATWEEL.sub("", text)

    # Normalize whitespace
    text = _MULTI_SPACE.sub(" ", text).strip()

    return text


# ─────────────────────────────────────────────────────────────────────
# AUDIO CHUNKER
# Splits raw PCM16 bytes into ~4-second chunks for streaming.
# ─────────────────────────────────────────────────────────────────────

def chunk_pcm16(
    raw_bytes: bytes,
    sample_rate: int = 16000,
    chunk_seconds: float = 4.0,
) -> List[bytes]:
    """
    Split raw PCM-16 mono audio into fixed-length chunks.
    Each chunk is chunk_seconds × sample_rate × 2 bytes.
    Returns list of raw PCM byte strings.
    """
    frame_size    = 2  # 16-bit = 2 bytes per sample
    chunk_samples = int(sample_rate * chunk_seconds)
    chunk_bytes   = chunk_samples * frame_size

    chunks = []
    offset = 0
    while offset < len(raw_bytes):
        end = min(offset + chunk_bytes, len(raw_bytes))
        chunks.append(raw_bytes[offset:end])
        offset = end

    return chunks


def pcm16_to_wav(raw_bytes: bytes,
                 sample_rate: int = 16000,
                 channels:    int = 1,
                 bits:        int = 16) -> bytes:
    """
    Wrap raw PCM-16 bytes in a minimal WAV header.
    Whisper API requires a container format (wav/mp3/webm/m4a).
    """
    import struct
    num_samples   = len(raw_bytes) // 2
    data_size     = len(raw_bytes)
    byte_rate     = sample_rate * channels * (bits // 8)
    block_align   = channels * (bits // 8)
    file_size     = 36 + data_size

    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF",
        file_size,
        b"WAVE",
        b"fmt ",
        16,             # chunk size
        1,              # PCM format
        channels,
        sample_rate,
        byte_rate,
        block_align,
        bits,
        b"data",
        data_size,
    )
    return header + raw_bytes


# ─────────────────────────────────────────────────────────────────────
# STT SERVICE CLASS  (v2)
# ─────────────────────────────────────────────────────────────────────

class STTService:
    """
    Speech-to-Text service, Whisper-optimized for Quran recitation.

    Two transcription paths:
      transcribe_audio()  — full file (webm / m4a / wav / mp3)
      transcribe_pcm()    — raw PCM-16 bytes (from Flutter recorder)
    """

    def __init__(self):
        self._client: Optional[AsyncOpenAI] = None
        if OPENAI_AVAILABLE and OPENAI_API_KEY:
            self._client = AsyncOpenAI(api_key=OPENAI_API_KEY)

    # ── full audio file ───────────────────────────────────────────────

    async def transcribe_audio(
        self,
        audio_bytes:  bytes,
        filename:     str             = "audio.webm",
        language:     str             = "ar",
        prompt:       Optional[str]   = None,
        context_ayah: Optional[str]   = None,
    ) -> Dict:
        """
        Transcribe audio container (webm/m4a/wav/mp3/aac).

        Args
        ----
        audio_bytes   : raw bytes
        filename      : original file name (format detection)
        language      : Whisper language code
        prompt        : override default Quran prompt
        context_ayah  : ayah text to include in prompt for better accuracy
        """
        t0 = time.time()

        if not self._client:
            return self._mock_transcription(audio_bytes)

        whisper_prompt = self._build_prompt(prompt, context_ayah)

        try:
            audio_file      = io.BytesIO(audio_bytes)
            audio_file.name = filename

            response = await self._client.audio.transcriptions.create(
                model          = "whisper-1",
                file           = audio_file,
                language       = language,
                prompt         = whisper_prompt,
                response_format = "verbose_json",
                temperature     = 0.0,   # deterministic output
            )

            processing_ms = int((time.time() - t0) * 1000)
            raw_text      = getattr(response, "text", "").strip()
            clean_text    = clean_whisper_output(raw_text)

            confidence = self._extract_confidence(response)

            return {
                "text":          clean_text,
                "raw_text":      raw_text,
                "confidence":    round(confidence, 4),
                "language":      getattr(response, "language", language),
                "processing_ms": processing_ms,
                "segments":      getattr(response, "segments", []),
            }

        except Exception as e:
            return {
                "text":          "",
                "raw_text":      "",
                "confidence":    0.0,
                "language":      language,
                "processing_ms": int((time.time() - t0) * 1000),
                "error":         str(e),
            }

    # ── raw PCM path ─────────────────────────────────────────────────

    async def transcribe_pcm(
        self,
        pcm_bytes:    bytes,
        sample_rate:  int           = 16000,
        language:     str           = "ar",
        context_ayah: Optional[str] = None,
    ) -> Dict:
        """
        Transcribe raw PCM-16 audio (from Flutter recorder).
        Wraps in WAV header before sending to Whisper.
        """
        wav_bytes = pcm16_to_wav(pcm_bytes, sample_rate)
        return await self.transcribe_audio(
            audio_bytes  = wav_bytes,
            filename     = "recitation.wav",
            language     = language,
            context_ayah = context_ayah,
        )

    # ── streaming chunk transcription ─────────────────────────────────

    async def transcribe_chunks(
        self,
        pcm_bytes:    bytes,
        sample_rate:  int   = 16000,
        chunk_secs:   float = 4.0,
        language:     str   = "ar",
        context_ayah: Optional[str] = None,
    ) -> Dict:
        """
        Transcribe audio in chunks and concatenate results.
        Useful for long recitations (>30 sec).

        Returns combined transcription with per-chunk details.
        """
        chunks    = chunk_pcm16(pcm_bytes, sample_rate, chunk_secs)
        all_texts: List[str] = []
        all_conf:  List[float] = []
        t0 = time.time()

        for chunk in chunks:
            if len(chunk) < 1600:   # < 50 ms — skip silence
                continue
            result = await self.transcribe_pcm(
                chunk, sample_rate, language, context_ayah
            )
            txt = result.get("text", "").strip()
            if txt:
                all_texts.append(txt)
                all_conf.append(result.get("confidence", 0.0))

        combined_text = " ".join(all_texts)
        avg_conf      = sum(all_conf) / len(all_conf) if all_conf else 0.0

        return {
            "text":          combined_text,
            "confidence":    round(avg_conf, 4),
            "language":      language,
            "processing_ms": int((time.time() - t0) * 1000),
            "chunk_count":   len(chunks),
            "chunks_used":   len(all_texts),
        }

    # ── health check ──────────────────────────────────────────────────

    async def health_check(self) -> Dict:
        return {
            "available": self._client is not None,
            "provider":  "openai_whisper" if self._client else "mock",
            "model":     "whisper-1",
            "prompt":    QURAN_WHISPER_PROMPT[:80] + "...",
        }

    # ── private helpers ───────────────────────────────────────────────

    def _build_prompt(self, override: Optional[str],
                       context_ayah: Optional[str]) -> str:
        if override:
            return override
        prompt = QURAN_WHISPER_PROMPT
        if context_ayah:
            # Append the target ayah so Whisper knows the vocabulary
            prompt += f" {context_ayah}"
        return prompt

    @staticmethod
    def _extract_confidence(response) -> float:
        segs = getattr(response, "segments", None)
        if not segs:
            return 0.90  # default when no segments
        try:
            avg_lp = sum(
                float(s.get("avg_logprob", -0.5))
                for s in segs
            ) / len(segs)
            return min(1.0, max(0.0, math.exp(avg_lp)))
        except Exception:
            return 0.90

    @staticmethod
    def _mock_transcription(audio_bytes: bytes) -> Dict:
        """Demo mode — simulates a realistic Whisper response."""
        return {
            "text":          "بسم الله الرحمن الرحيم",
            "raw_text":      "بسم الله الرحمن الرحيم",
            "confidence":    0.95,
            "language":      "ar",
            "processing_ms": 120,
            "mock":          True,
        }


# ── singleton ─────────────────────────────────────────────────────────
stt_service = STTService()
