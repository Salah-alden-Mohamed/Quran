"""
Pydantic Models for API request/response schemas
"""
from pydantic import BaseModel, EmailStr, Field
from typing import List, Optional, Dict, Any
from datetime import datetime
from uuid import UUID


# ============================================================
# AUTH MODELS
# ============================================================

class UserRegister(BaseModel):
    email: EmailStr
    username: str = Field(..., min_length=3, max_length=50)
    password: str = Field(..., min_length=8)
    full_name: Optional[str] = None

class UserLogin(BaseModel):
    email: EmailStr
    password: str

class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user_id: str
    username: str


# ============================================================
# QURAN MODELS
# ============================================================

class WordModel(BaseModel):
    position: int
    text: str
    translation: Optional[str] = None

class AyahModel(BaseModel):
    surah_number: int
    ayah_number: int
    text_uthmani: str
    text_simple: Optional[str] = None
    translation_en: Optional[str] = None
    words: Optional[List[WordModel]] = None
    juz: Optional[int] = None
    page: Optional[int] = None
    audio_url: Optional[str] = None

class SurahModel(BaseModel):
    number: int
    name_arabic: str
    name_english: str
    ayah_count: int
    revelation_type: str
    ayahs: Optional[List[AyahModel]] = None


# ============================================================
# RECITATION MODELS
# ============================================================

class RecitationRequest(BaseModel):
    """Request to process a recitation attempt"""
    surah_number: int = Field(..., ge=1, le=114)
    ayah_number: int = Field(..., ge=1)
    session_id: Optional[str] = None
    # user_text is set when sending text directly (for testing)
    user_text: Optional[str] = None

class WordComparisonResult(BaseModel):
    position: int
    correct_word: str
    said_word: Optional[str] = None
    status: str  # correct | wrong | missing | extra
    similarity: float

class RecitationResponse(BaseModel):
    """Response from recitation processing"""
    surah_number: int
    ayah_number: int
    ayah_text: str
    user_text: str
    
    words: List[WordComparisonResult]
    correct: List[int]
    wrong: List[Dict[str, Any]]
    missing: List[int]
    extra: List[str]
    
    accuracy_score: float
    word_accuracy: float
    next_hint: str
    feedback_message: str
    
    total_words: int
    correct_count: int
    wrong_count: int
    missing_count: int
    
    processing_ms: Optional[int] = None
    session_id: Optional[str] = None

class HintRequest(BaseModel):
    surah_number: int
    ayah_number: int
    word_position: int  # Which word to hint at

class SessionCreateRequest(BaseModel):
    surah_number: int
    ayah_start: int
    ayah_end: int
    mode: str = "recitation"  # recitation | memorization | review

class SessionResponse(BaseModel):
    session_id: str
    surah_number: int
    ayah_start: int
    ayah_end: int
    mode: str
    created_at: str


# ============================================================
# PROGRESS MODELS
# ============================================================

class ProgressModel(BaseModel):
    surah_number: int
    ayah_number: int
    status: str
    best_accuracy: float
    attempt_count: int
    last_practiced: Optional[datetime] = None

class UserStatsModel(BaseModel):
    total_sessions: int
    avg_accuracy: float
    total_ayahs_recited: int
    streak_days: int
    common_mistakes: List[Dict]
