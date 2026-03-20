"""
STT Service — Speech to Text using OpenAI Whisper
Handles audio file processing, Arabic STT, and Quran-aware preprocessing
"""
import os
import io
import asyncio
import tempfile
from typing import Optional, Dict
import httpx

# Try to import openai
try:
    from openai import AsyncOpenAI
    OPENAI_AVAILABLE = True
except ImportError:
    OPENAI_AVAILABLE = False

OPENAI_API_KEY = os.getenv("OPENAI_API_KEY", "")


class STTService:
    """
    Speech-to-Text service using OpenAI Whisper API.
    Optimized for Arabic Quran recitation.
    
    Phase 1: OpenAI Whisper API
    Phase 2: Self-hosted Whisper (whisper.cpp) for lower latency
    Phase 3: Custom fine-tuned Whisper on Quran corpus
    """
    
    def __init__(self):
        self._client: Optional[AsyncOpenAI] = None
        if OPENAI_AVAILABLE and OPENAI_API_KEY:
            self._client = AsyncOpenAI(api_key=OPENAI_API_KEY)
    
    async def transcribe_audio(
        self,
        audio_bytes: bytes,
        filename: str = "audio.webm",
        language: str = "ar",
        prompt: Optional[str] = None,
    ) -> Dict:
        """
        Transcribe audio to Arabic text using Whisper.
        
        Args:
            audio_bytes: Raw audio bytes (webm, mp4, wav, m4a supported)
            filename: Original filename (for format detection)
            language: Language code (ar for Arabic)
            prompt: Optional context prompt to help Whisper
        
        Returns:
            {
                "text": "transcribed text",
                "confidence": 0.0-1.0,
                "language": "ar",
                "processing_ms": 0
            }
        """
        import time
        start_time = time.time()
        
        if not self._client:
            # Demo mode — return mock transcription
            return self._mock_transcription(audio_bytes)
        
        try:
            # Build Quran-specific prompt for better accuracy
            whisper_prompt = prompt or self._build_quran_prompt()
            
            # Create file-like object
            audio_file = io.BytesIO(audio_bytes)
            audio_file.name = filename
            
            # Call Whisper API
            response = await self._client.audio.transcriptions.create(
                model="whisper-1",
                file=audio_file,
                language=language,
                prompt=whisper_prompt,
                response_format="verbose_json",
            )
            
            processing_ms = int((time.time() - start_time) * 1000)
            
            # Extract confidence from segments if available
            confidence = 1.0
            if hasattr(response, 'segments') and response.segments:
                avg_logprob = sum(
                    s.get('avg_logprob', -1) for s in response.segments
                ) / len(response.segments)
                # Convert log probability to 0-1 range
                import math
                confidence = min(1.0, max(0.0, math.exp(avg_logprob)))
            
            return {
                "text": response.text.strip(),
                "confidence": round(confidence, 4),
                "language": getattr(response, 'language', language),
                "processing_ms": processing_ms,
                "segments": getattr(response, 'segments', []),
            }
        
        except Exception as e:
            return {
                "text": "",
                "confidence": 0.0,
                "language": language,
                "processing_ms": 0,
                "error": str(e),
            }
    
    def _build_quran_prompt(self) -> str:
        """
        Build a context prompt for Whisper to improve Quran recitation accuracy.
        Whisper uses the prompt to calibrate vocabulary and pronunciation.
        """
        return (
            "بسم الله الرحمن الرحيم. "
            "هذا تلاوة من القرآن الكريم. "
            "الحمد لله رب العالمين. الرحمن الرحيم. "
            "مالك يوم الدين. إياك نعبد وإياك نستعين."
        )
    
    def _mock_transcription(self, audio_bytes: bytes) -> Dict:
        """
        Mock transcription for demo mode (no API key needed).
        Returns a realistic-looking response.
        """
        return {
            "text": "بسم الله الرحمن الرحيم",
            "confidence": 0.95,
            "language": "ar",
            "processing_ms": 150,
            "mock": True,
        }
    
    async def health_check(self) -> Dict:
        """Check if STT service is available"""
        return {
            "available": self._client is not None,
            "provider": "openai_whisper" if self._client else "mock",
            "model": "whisper-1",
        }


# Singleton
stt_service = STTService()
