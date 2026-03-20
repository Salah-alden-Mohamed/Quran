"""
API Endpoints Documentation
"""

ENDPOINTS = """
╔══════════════════════════════════════════════════════════════════╗
║           QURAN AI APP — COMPLETE API REFERENCE                  ║
╚══════════════════════════════════════════════════════════════════╝

BASE URL: https://8000-ip5isy0d8ofnessru5vgu-5c13a017.sandbox.novita.ai

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
SYSTEM
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
GET  /                   → Landing page
GET  /health             → System health check
GET  /docs               → Swagger UI (interactive docs)
GET  /redoc              → ReDoc documentation
GET  /demo               → Demo Web App (Tarteel-inspired UI)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
QURAN DATA
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
GET  /api/v1/quran/surahs              → List all 114 surahs
GET  /api/v1/quran/surah/{n}           → Full surah with ayahs
GET  /api/v1/quran/ayah/{s}/{a}        → Single ayah
GET  /api/v1/quran/page/{n}            → Quran page (1-604)
GET  /api/v1/quran/search?q={text}     → Search Quran text

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
RECITATION (CORE FEATURE ⭐)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
POST /api/v1/recitation/audio          → Submit audio file → AI analysis
  Body: multipart/form-data
  Fields: surah_number, ayah_number, audio (file), session_id (opt)
  Returns: Full word comparison result

POST /api/v1/recitation/text           → Submit text → comparison
  Body: JSON {surah_number, ayah_number, user_text, session_id}
  Returns: Full word comparison result

POST /api/v1/recitation/hint           → Get word hint
  Body: JSON {surah_number, ayah_number, word_position}
  Returns: {hint, full_ayah, total_words}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
SESSIONS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
POST /api/v1/session/create            → Create session
GET  /api/v1/session/{id}              → Get session details

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
PROGRESS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
GET  /api/v1/progress/surah/{n}        → Get surah progress
POST /api/v1/progress/update           → Update progress

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
ANALYTICS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
GET  /api/v1/analytics/mistakes/{uid}  → Common mistakes
GET  /api/v1/stt/status                → STT service status
"""

RESPONSE_SCHEMA = """
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
RECITATION RESPONSE SCHEMA
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
{
  "status": "success",
  "data": {
    "surah_number": 1,
    "ayah_number": 2,
    "ayah_text": "ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ",
    "user_text": "الحمد لله رب العلمين",
    
    "words": [
      {
        "position": 1,
        "correct_word": "ٱلْحَمْدُ",
        "said_word": "الحمد",
        "status": "correct",    ← correct | wrong | missing | extra
        "similarity": 1.0
      },
      {
        "position": 4,
        "correct_word": "ٱلْعَٰلَمِينَ",
        "said_word": "العلمين",
        "status": "wrong",
        "similarity": 0.83
      }
    ],
    
    "correct": [1, 2, 3],        ← positions of correct words
    "wrong": [                   ← wrong word details
      {
        "position": 4,
        "correct": "ٱلْعَٰلَمِينَ",
        "said": "العلمين",
        "similarity": 0.83
      }
    ],
    "missing": [],               ← positions of missing words
    "extra": [],                 ← extra words user said
    
    "accuracy_score": 87.5,      ← 0-100, weighted
    "word_accuracy": 75.0,       ← pure word match %
    "next_hint": "ٱلْعَٰلَمِينَ", ← next word to correct
    "feedback_message": "جيد جداً...",
    
    "total_words": 4,
    "correct_count": 3,
    "wrong_count": 1,
    "missing_count": 0,
    "processing_ms": 12
  }
}
"""

if __name__ == '__main__':
    print(ENDPOINTS)
    print(RESPONSE_SCHEMA)
