# 🕌 Quran Recitation AI App — Full System Architecture

## Overview

A production-ready, AI-powered Quran Recitation, Memorization & Correction platform.
Inspired by Tarteel's UX but rebuilt with a more advanced, scalable, modular architecture.

---

## 🏗️ Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                        CLIENT LAYER                                  │
│                                                                      │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │                   Flutter Mobile App                          │   │
│  │  ┌──────────┐  ┌───────────┐  ┌──────────┐  ┌───────────┐  │   │
│  │  │  Quran   │  │  Memory   │  │Recitation│  │  Profile  │  │   │
│  │  │  Reader  │  │   Mode    │  │   Mode   │  │& Progress │  │   │
│  │  └────┬─────┘  └─────┬─────┘  └────┬─────┘  └─────┬─────┘  │   │
│  │       └──────────────┴──────────────┴──────────────┘        │   │
│  │                    State Management (Riverpod)               │   │
│  │  ┌───────────────────────────────────────────────────────┐  │   │
│  │  │          Audio Recorder (flutter_sound)               │  │   │
│  │  │          Offline Cache (Hive / SQLite)                │  │   │
│  │  │          Arabic Text Renderer (RTL Engine)            │  │   │
│  │  └───────────────────────────────────────────────────────┘  │   │
│  └──────────────────────────────────────────────────────────────┘   │
└──────────────────────────────┬──────────────────────────────────────┘
                               │ HTTPS / WebSocket
┌──────────────────────────────▼──────────────────────────────────────┐
│                         API GATEWAY LAYER                            │
│              FastAPI (Python) — Async — Production ASGI              │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │  /api/v1/auth    /api/v1/quran    /api/v1/recitation         │   │
│  │  /api/v1/user    /api/v1/search   /api/v1/analytics          │   │
│  └──────────────────────────────────────────────────────────────┘   │
└──────────────────────────────┬──────────────────────────────────────┘
                               │
         ┌─────────────────────┼─────────────────────┐
         │                     │                     │
┌────────▼────────┐  ┌────────▼────────┐  ┌────────▼────────┐
│   CORE ENGINE   │  │   AI SERVICES   │  │  CACHE LAYER    │
│                 │  │                 │  │                 │
│ Text Normalizer │  │ Whisper STT     │  │ Redis           │
│ Tokenizer       │  │ (OpenAI API)    │  │ Ayah Cache      │
│ Levenshtein     │  │                 │  │ Session Cache   │
│ Comparator      │  │ Phase 2:        │  │                 │
│ Mistake Mapper  │  │ Custom Whisper  │  │                 │
│ Hint Generator  │  │ Fine-tuned on   │  │                 │
│                 │  │ Quran corpus    │  │                 │
│ Phase 4:        │  │                 │  │                 │
│ Tajweed Engine  │  │ Phase 4:        │  │                 │
│                 │  │ Phoneme AI      │  │                 │
└────────┬────────┘  └────────┬────────┘  └────────┬────────┘
         │                     │                     │
┌────────▼─────────────────────▼─────────────────────▼────────────────┐
│                        DATA LAYER (PostgreSQL)                        │
│  ┌───────────┐ ┌──────────┐ ┌────────┐ ┌───────────┐ ┌──────────┐  │
│  │   users   │ │  surahs  │ │ ayahs  │ │  words    │ │recitation│  │
│  │           │ │          │ │        │ │           │ │ sessions │  │
│  └───────────┘ └──────────┘ └────────┘ └───────────┘ └──────────┘  │
│  ┌───────────┐ ┌──────────────────────────────────────────────────┐  │
│  │ mistakes  │ │         user_progress / bookmarks               │  │
│  └───────────┘ └──────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 🔄 Recitation Data Flow

```
┌─────────┐     ┌──────────┐     ┌──────────────┐     ┌────────────────┐
│  USER   │────▶│ FLUTTER  │────▶│   FASTAPI    │────▶│ WHISPER (STT)  │
│ SPEAKS  │     │ RECORDS  │     │  RECEIVES    │     │ Arabic Speech  │
│         │     │ AUDIO    │     │  AUDIO FILE  │     │ → Text         │
└─────────┘     └──────────┘     └──────┬───────┘     └───────┬────────┘
                                        │                     │
                                        ▼                     ▼
┌─────────────────────────────────────────────────────────────────────┐
│                    COMPARISON ENGINE                                 │
│                                                                     │
│  1. Normalize(ayah_text)  ←→  Normalize(whisper_output)            │
│  2. Tokenize both into word arrays                                  │
│  3. Run Levenshtein word-level alignment                            │
│  4. Map: CORRECT ✅ | WRONG ❌ | MISSING ⬜                         │
│  5. Generate next_hint                                              │
└──────────────────────────────┬──────────────────────────────────────┘
                               │
                               ▼
              ┌────────────────────────────┐
              │    STRUCTURED RESPONSE      │
              │  {                          │
              │    correct: [w1, w5],       │
              │    wrong: [{w2→said_w}],    │
              │    missing: [w3, w4],       │
              │    score: 0.72,             │
              │    next_hint: "وَمِن"       │
              │  }                          │
              └──────────────┬─────────────┘
                             │
                             ▼
              ┌──────────────────────────────┐
              │     FLUTTER UI RENDERING      │
              │                              │
              │  يَا أَيُّهَا ٱلنَّاسُ       │
              │  ✅green  ❌red  ⬜grey       │
              │                              │
              │  [💡 Hint] [🔄 Retry]        │
              └──────────────────────────────┘
```

---

## 📐 Design Principles

| Principle | Implementation |
|-----------|---------------|
| Modularity | Each engine (STT, Compare, Tajweed) is a separate service |
| Scalability | Async FastAPI + PostgreSQL + Redis |
| Accuracy | Arabic normalization + Levenshtein alignment |
| Offline-first | Flutter Hive cache for ayahs |
| Extensibility | Phase-based AI improvements |

---

## 🛣️ Implementation Phases

| Phase | Feature | Status |
|-------|---------|--------|
| 1 | Quran Viewer + DB + API | MVP |
| 2 | Voice Recording + Whisper STT | MVP |
| 3 | Comparison Engine + Highlighting | MVP |
| 4 | Smart Feedback + Hints | MVP |
| 5 | Tajweed Detection AI | Future |
| 6 | Custom Fine-tuned Whisper | Future |
| 7 | Phoneme-based Comparison | Future |
