-- =================================================================
-- QURAN AI  — DATABASE SCHEMA v2  (Production Upgrade)
-- =================================================================
-- Changes from v1:
--   words        : added phoneme_signature (TEXT)
--   recitations  : added confidence_score (FLOAT), latency_ms (INT)
--   mistakes     : added phonetic_distance (FLOAT), layer_used (TEXT)
--   NEW: ws_sessions — WebSocket session tracking
--   NEW: ayah_cache  — precomputed word tokens
-- =================================================================

-- ── extensions ───────────────────────────────────────────────────────
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";   -- fuzzy text search

-- ── users ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS users (
    id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    username      VARCHAR(100) UNIQUE NOT NULL,
    email         VARCHAR(255) UNIQUE NOT NULL,
    hashed_pw     VARCHAR(255) NOT NULL,
    created_at    TIMESTAMPTZ DEFAULT NOW(),
    last_login    TIMESTAMPTZ,
    total_ayahs   INTEGER DEFAULT 0,
    memorized_count INTEGER DEFAULT 0,
    streak_days   INTEGER DEFAULT 0,
    settings      JSONB DEFAULT '{}'::jsonb
);
CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);

-- ── surahs ───────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS surahs (
    id              SERIAL PRIMARY KEY,
    number          INTEGER UNIQUE NOT NULL CHECK (number BETWEEN 1 AND 114),
    name_arabic     VARCHAR(100) NOT NULL,
    name_english    VARCHAR(100),
    name_transliteration VARCHAR(100),
    total_ayahs     INTEGER NOT NULL,
    revelation_type VARCHAR(10) CHECK (revelation_type IN ('Meccan','Medinan')),
    juz_start       INTEGER,
    page_start      INTEGER
);

-- ── ayahs ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS ayahs (
    id              SERIAL PRIMARY KEY,
    surah_number    INTEGER NOT NULL REFERENCES surahs(number),
    ayah_number     INTEGER NOT NULL,
    text_uthmani    TEXT NOT NULL,       -- never modify — Uthmani Quran text
    text_simple     TEXT,               -- without tashkeel
    text_normalized TEXT,               -- fully normalized for comparison
    total_words     INTEGER,
    juz             INTEGER,
    page            INTEGER,
    sajda           BOOLEAN DEFAULT FALSE,
    UNIQUE (surah_number, ayah_number)
);
CREATE INDEX IF NOT EXISTS idx_ayahs_surah    ON ayahs(surah_number);
CREATE INDEX IF NOT EXISTS idx_ayahs_page     ON ayahs(page);
CREATE INDEX IF NOT EXISTS idx_ayahs_norm_gin ON ayahs USING gin(text_normalized gin_trgm_ops);

-- ── words ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS words (
    id              SERIAL PRIMARY KEY,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    position        INTEGER NOT NULL,           -- 1-indexed within ayah
    text_uthmani    TEXT NOT NULL,
    text_normalized TEXT NOT NULL,
    phoneme_signature TEXT,                     -- NEW v2: phoneme group IDs
    root            VARCHAR(20),                -- Arabic 3-letter root
    morphology      JSONB,                      -- pos, case, etc.
    UNIQUE (surah_number, ayah_number, position),
    FOREIGN KEY (surah_number, ayah_number)
        REFERENCES ayahs(surah_number, ayah_number)
);
CREATE INDEX IF NOT EXISTS idx_words_ayah     ON words(surah_number, ayah_number);
CREATE INDEX IF NOT EXISTS idx_words_norm     ON words(text_normalized);

-- ── recitations ──────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS recitations (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    mode            VARCHAR(20) DEFAULT 'recitation',
    audio_path      TEXT,
    raw_stt_text    TEXT,
    corrected_text  TEXT,
    accuracy_score  FLOAT,
    word_accuracy   FLOAT,
    confidence_score FLOAT,                    -- NEW v2: avg word confidence
    latency_ms      INTEGER,                   -- NEW v2: total processing time
    engine_version  VARCHAR(10) DEFAULT 'v2',
    words_result    JSONB,                     -- full per-word result array
    created_at      TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_rec_user       ON recitations(user_id);
CREATE INDEX IF NOT EXISTS idx_rec_surah      ON recitations(surah_number, ayah_number);
CREATE INDEX IF NOT EXISTS idx_rec_created    ON recitations(created_at DESC);

-- ── mistakes ─────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS mistakes (
    id              SERIAL PRIMARY KEY,
    user_id         UUID REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    word_position   INTEGER NOT NULL,
    correct_word    TEXT NOT NULL,
    said_word       TEXT,
    status          VARCHAR(20),    -- wrong|missing|almost_correct
    similarity      FLOAT,
    phonetic_distance FLOAT,                   -- NEW v2
    layer_used      VARCHAR(20),               -- NEW v2: exact|fuzzy|phonetic|dp
    error_type      VARCHAR(20),
    count           INTEGER DEFAULT 1,         -- repeated mistake counter
    last_seen       TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (user_id, surah_number, ayah_number, word_position, correct_word)
);
CREATE INDEX IF NOT EXISTS idx_mistakes_user  ON mistakes(user_id);
CREATE INDEX IF NOT EXISTS idx_mistakes_word  ON mistakes(surah_number, ayah_number, word_position);

-- ── progress ─────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS user_progress (
    id              SERIAL PRIMARY KEY,
    user_id         UUID REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    best_accuracy   FLOAT DEFAULT 0,
    attempt_count   INTEGER DEFAULT 0,
    memorized       BOOLEAN DEFAULT FALSE,
    last_attempt    TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE (user_id, surah_number, ayah_number)
);
CREATE INDEX IF NOT EXISTS idx_progress_user  ON user_progress(user_id, surah_number);

-- ── WebSocket sessions ────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS ws_sessions (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID REFERENCES users(id) ON DELETE SET NULL,
    surah_number    INTEGER,
    ayah_number     INTEGER,
    status          VARCHAR(20) DEFAULT 'active',  -- active|completed|error
    connected_at    TIMESTAMPTZ DEFAULT NOW(),
    disconnected_at TIMESTAMPTZ,
    total_chunks    INTEGER DEFAULT 0,
    avg_latency_ms  FLOAT,
    final_accuracy  FLOAT
);

-- ── ayah word cache (precomputed tokens) ─────────────────────────────
CREATE TABLE IF NOT EXISTS ayah_word_cache (
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    words_uthmani   TEXT[] NOT NULL,
    words_normalized TEXT[] NOT NULL,
    phoneme_sigs    TEXT[],
    PRIMARY KEY (surah_number, ayah_number)
);

-- ── sample data fixtures ──────────────────────────────────────────────
-- Insert Al-Fatiha surah header
INSERT INTO surahs (number, name_arabic, name_english, name_transliteration,
                    total_ayahs, revelation_type, juz_start, page_start)
VALUES (1, 'الفاتحة', 'The Opening', 'Al-Fatiha', 7, 'Meccan', 1, 1)
ON CONFLICT (number) DO NOTHING;

-- Insert Al-Baqarah surah header
INSERT INTO surahs (number, name_arabic, name_english, name_transliteration,
                    total_ayahs, revelation_type, juz_start, page_start)
VALUES (2, 'البقرة', 'The Cow', 'Al-Baqarah', 286, 'Medinan', 1, 2)
ON CONFLICT (number) DO NOTHING;

-- Al-Fatiha ayahs
INSERT INTO ayahs (surah_number, ayah_number, text_uthmani, text_normalized, total_words, juz, page)
VALUES
(1, 1, 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ',
    'بسم الله الرحمن الرحيم', 4, 1, 1),
(1, 2, 'ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ',
    'الحمد لله رب العالمين', 4, 1, 1),
(1, 3, 'ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ',
    'الرحمن الرحيم', 2, 1, 1),
(1, 4, 'مَٰلِكِ يَوۡمِ ٱلدِّينِ',
    'مالك يوم الدين', 3, 1, 1),
(1, 5, 'إِيَّاكَ نَعۡبُدُ وَإِيَّاكَ نَسۡتَعِينُ',
    'إياك نعبد وإياك نستعين', 4, 1, 1),
(1, 6, 'ٱهۡدِنَا ٱلصِّرَٰطَ ٱلۡمُسۡتَقِيمَ',
    'اهدنا الصراط المستقيم', 3, 1, 1),
(1, 7, 'صِرَٰطَ ٱلَّذِينَ أَنۡعَمۡتَ عَلَيۡهِمۡ غَيۡرِ ٱلۡمَغۡضُوبِ عَلَيۡهِمۡ وَلَا ٱلضَّآلِّينَ',
    'صراط الذين أنعمت عليهم غير المغضوب عليهم ولا الضالين', 9, 1, 1)
ON CONFLICT (surah_number, ayah_number) DO NOTHING;

-- =================================================================
-- MIGRATION SCRIPT  (v1 → v2 column additions)
-- Run these ALTER statements on existing v1 databases:
-- =================================================================
-- ALTER TABLE words       ADD COLUMN IF NOT EXISTS phoneme_signature TEXT;
-- ALTER TABLE recitations ADD COLUMN IF NOT EXISTS confidence_score FLOAT;
-- ALTER TABLE recitations ADD COLUMN IF NOT EXISTS latency_ms INTEGER;
-- ALTER TABLE recitations ADD COLUMN IF NOT EXISTS engine_version VARCHAR(10) DEFAULT 'v2';
-- ALTER TABLE mistakes    ADD COLUMN IF NOT EXISTS phonetic_distance FLOAT;
-- ALTER TABLE mistakes    ADD COLUMN IF NOT EXISTS layer_used VARCHAR(20);
-- ALTER TABLE mistakes    ADD COLUMN IF NOT EXISTS count INTEGER DEFAULT 1;
