-- ============================================================
-- QURAN RECITATION APP — PostgreSQL Database Schema
-- Production-ready schema with full normalization
-- ============================================================

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm"; -- For fuzzy Arabic text search

-- ============================================================
-- USERS TABLE
-- ============================================================
CREATE TABLE users (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email           VARCHAR(255) UNIQUE NOT NULL,
    username        VARCHAR(100) UNIQUE NOT NULL,
    password_hash   VARCHAR(255) NOT NULL,
    full_name       VARCHAR(200),
    avatar_url      TEXT,
    preferred_reciter VARCHAR(100) DEFAULT 'mishary_alafasy',
    memorization_level VARCHAR(50) DEFAULT 'beginner',  -- beginner, intermediate, advanced, hafiz
    last_surah      INTEGER DEFAULT 1,
    last_ayah       INTEGER DEFAULT 1,
    streak_days     INTEGER DEFAULT 0,
    total_ayahs_memorized INTEGER DEFAULT 0,
    is_active       BOOLEAN DEFAULT TRUE,
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_users_username ON users(username);

-- ============================================================
-- SURAHS TABLE
-- ============================================================
CREATE TABLE surahs (
    id              SERIAL PRIMARY KEY,
    number          INTEGER UNIQUE NOT NULL,  -- 1-114
    name_arabic     VARCHAR(100) NOT NULL,    -- الفاتحة
    name_english    VARCHAR(100) NOT NULL,    -- Al-Fatihah
    name_transliteration VARCHAR(100),        -- Al-Fatiha
    revelation_type VARCHAR(20) NOT NULL,     -- meccan / medinan
    ayah_count      INTEGER NOT NULL,
    order_in_revelation INTEGER,
    pages_from      INTEGER,
    pages_to        INTEGER,
    description_en  TEXT,
    audio_url       TEXT,                     -- Base URL for recitation audio
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_surahs_number ON surahs(number);

-- ============================================================
-- AYAHS TABLE
-- ============================================================
CREATE TABLE ayahs (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    surah_id        INTEGER NOT NULL REFERENCES surahs(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    text_uthmani    TEXT NOT NULL,           -- Full tashkeel (Uthmani script) — DO NOT MODIFY
    text_simple     TEXT NOT NULL,           -- Simplified text with basic tashkeel
    text_normalized TEXT NOT NULL,           -- No tashkeel, normalized letters (for comparison)
    translation_en  TEXT,
    translation_ur  TEXT,
    juz_number      INTEGER,                 -- 1-30
    page_number     INTEGER,
    rub_number      INTEGER,                 -- 1/4 of Juz
    hizb_number     INTEGER,
    sajda           BOOLEAN DEFAULT FALSE,   -- Has prostration
    audio_url       TEXT,
    duration_ms     INTEGER,
    UNIQUE(surah_number, ayah_number)
);

CREATE INDEX idx_ayahs_surah ON ayahs(surah_id);
CREATE INDEX idx_ayahs_surah_ayah ON ayahs(surah_number, ayah_number);
CREATE INDEX idx_ayahs_juz ON ayahs(juz_number);
CREATE INDEX idx_ayahs_page ON ayahs(page_number);
-- Full-text search on normalized text
CREATE INDEX idx_ayahs_text_trgm ON ayahs USING gin(text_normalized gin_trgm_ops);

-- ============================================================
-- WORDS TABLE (Word-level indexing for precise highlighting)
-- ============================================================
CREATE TABLE words (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    ayah_id         UUID NOT NULL REFERENCES ayahs(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    word_position   INTEGER NOT NULL,        -- 1-based position in ayah
    text_uthmani    TEXT NOT NULL,           -- With full tashkeel
    text_simple     TEXT NOT NULL,           -- Basic
    text_normalized TEXT NOT NULL,           -- No tashkeel
    transliteration VARCHAR(200),
    translation_en  VARCHAR(200),
    audio_url       TEXT,
    audio_start_ms  INTEGER,                 -- Start timestamp in ayah audio
    audio_end_ms    INTEGER,                 -- End timestamp in ayah audio
    UNIQUE(surah_number, ayah_number, word_position)
);

CREATE INDEX idx_words_ayah ON words(ayah_id);
CREATE INDEX idx_words_position ON words(surah_number, ayah_number, word_position);

-- ============================================================
-- RECITATION SESSIONS
-- ============================================================
CREATE TABLE recitation_sessions (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number_start INTEGER NOT NULL,
    ayah_number_end INTEGER NOT NULL,
    mode            VARCHAR(30) NOT NULL,     -- 'recitation', 'memorization', 'review'
    started_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    ended_at        TIMESTAMP WITH TIME ZONE,
    total_ayahs     INTEGER DEFAULT 0,
    completed_ayahs INTEGER DEFAULT 0,
    accuracy_score  DECIMAL(5,2),            -- 0.00 - 100.00
    total_words     INTEGER DEFAULT 0,
    correct_words   INTEGER DEFAULT 0,
    wrong_words     INTEGER DEFAULT 0,
    missing_words   INTEGER DEFAULT 0,
    hints_used      INTEGER DEFAULT 0,
    retries         INTEGER DEFAULT 0,
    is_completed    BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_sessions_user ON recitation_sessions(user_id);
CREATE INDEX idx_sessions_surah ON recitation_sessions(surah_number);
CREATE INDEX idx_sessions_date ON recitation_sessions(started_at);

-- ============================================================
-- RECITATION ATTEMPTS (Per-ayah attempts within a session)
-- ============================================================
CREATE TABLE recitation_attempts (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    session_id      UUID NOT NULL REFERENCES recitation_sessions(id) ON DELETE CASCADE,
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    attempt_number  INTEGER DEFAULT 1,       -- Multiple attempts per ayah
    audio_file_url  TEXT,                    -- Stored audio
    whisper_output  TEXT,                    -- Raw STT output
    accuracy_score  DECIMAL(5,2),
    correct_words   INTEGER DEFAULT 0,
    wrong_words     INTEGER DEFAULT 0,
    missing_words   INTEGER DEFAULT 0,
    hints_used      INTEGER DEFAULT 0,
    processing_ms   INTEGER,                 -- API response time
    comparison_result JSONB,                 -- Full comparison result
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_attempts_session ON recitation_attempts(session_id);
CREATE INDEX idx_attempts_user_ayah ON recitation_attempts(user_id, surah_number, ayah_number);

-- ============================================================
-- MISTAKES TABLE (Granular mistake tracking)
-- ============================================================
CREATE TABLE mistakes (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    attempt_id      UUID NOT NULL REFERENCES recitation_attempts(id) ON DELETE CASCADE,
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    word_position   INTEGER NOT NULL,
    correct_word    TEXT NOT NULL,           -- What it should be
    said_word       TEXT,                    -- What user said (null if missing)
    mistake_type    VARCHAR(30) NOT NULL,    -- 'wrong' | 'missing' | 'extra'
    similarity_score DECIMAL(5,4),          -- Levenshtein similarity
    tajweed_errors  JSONB,                  -- Phase 4: Tajweed-specific errors
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_mistakes_user ON mistakes(user_id);
CREATE INDEX idx_mistakes_word ON mistakes(surah_number, ayah_number, word_position);
CREATE INDEX idx_mistakes_type ON mistakes(mistake_type);
-- Aggregate most common mistakes per user
CREATE INDEX idx_mistakes_user_word ON mistakes(user_id, surah_number, ayah_number, word_position);

-- ============================================================
-- USER PROGRESS (Per-surah progress tracking)
-- ============================================================
CREATE TABLE user_progress (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    status          VARCHAR(30) DEFAULT 'not_started',  -- not_started, in_progress, memorized
    best_accuracy   DECIMAL(5,2) DEFAULT 0,
    attempt_count   INTEGER DEFAULT 0,
    last_practiced  TIMESTAMP WITH TIME ZONE,
    memorized_at    TIMESTAMP WITH TIME ZONE,
    UNIQUE(user_id, surah_number, ayah_number)
);

CREATE INDEX idx_progress_user ON user_progress(user_id);
CREATE INDEX idx_progress_status ON user_progress(user_id, status);

-- ============================================================
-- BOOKMARKS
-- ============================================================
CREATE TABLE bookmarks (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    surah_number    INTEGER NOT NULL,
    ayah_number     INTEGER NOT NULL,
    note            TEXT,
    color           VARCHAR(20) DEFAULT 'yellow',
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(user_id, surah_number, ayah_number)
);

CREATE INDEX idx_bookmarks_user ON bookmarks(user_id);

-- ============================================================
-- TAJWEED RULES (Phase 4 — populated later)
-- ============================================================
CREATE TABLE tajweed_rules (
    id              SERIAL PRIMARY KEY,
    name_arabic     VARCHAR(100),
    name_english    VARCHAR(100) NOT NULL,
    rule_type       VARCHAR(50) NOT NULL,    -- madd, ghunna, idgham, etc.
    description     TEXT,
    example_word    TEXT,
    color_code      VARCHAR(7)               -- Hex color for highlighting
);

-- ============================================================
-- WORD TAJWEED MAPPINGS (Phase 4)
-- ============================================================
CREATE TABLE word_tajweed (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    word_id         UUID NOT NULL REFERENCES words(id) ON DELETE CASCADE,
    rule_id         INTEGER NOT NULL REFERENCES tajweed_rules(id),
    char_start      INTEGER,                 -- Character position within word
    char_end        INTEGER
);

CREATE INDEX idx_word_tajweed_word ON word_tajweed(word_id);

-- ============================================================
-- AUDIT LOG
-- ============================================================
CREATE TABLE audit_log (
    id              BIGSERIAL PRIMARY KEY,
    user_id         UUID REFERENCES users(id),
    action          VARCHAR(100) NOT NULL,
    resource        VARCHAR(100),
    details         JSONB,
    ip_address      INET,
    created_at      TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_audit_user ON audit_log(user_id);
CREATE INDEX idx_audit_created ON audit_log(created_at);

-- ============================================================
-- TRIGGERS — auto-update updated_at
-- ============================================================
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_users_updated_at
    BEFORE UPDATE ON users
    FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ============================================================
-- VIEWS — Common query aggregations
-- ============================================================

-- User dashboard stats
CREATE VIEW user_stats AS
SELECT
    u.id,
    u.username,
    u.streak_days,
    u.total_ayahs_memorized,
    COUNT(DISTINCT rs.id) AS total_sessions,
    AVG(rs.accuracy_score) AS avg_accuracy,
    SUM(rs.total_ayahs) AS total_ayahs_recited,
    SUM(rs.hints_used) AS total_hints_used
FROM users u
LEFT JOIN recitation_sessions rs ON u.id = rs.user_id
GROUP BY u.id, u.username, u.streak_days, u.total_ayahs_memorized;

-- Most common mistakes per user
CREATE VIEW user_common_mistakes AS
SELECT
    m.user_id,
    m.surah_number,
    m.ayah_number,
    m.word_position,
    m.correct_word,
    COUNT(*) AS mistake_count,
    AVG(m.similarity_score) AS avg_similarity
FROM mistakes m
GROUP BY m.user_id, m.surah_number, m.ayah_number, m.word_position, m.correct_word
ORDER BY mistake_count DESC;

COMMENT ON TABLE users IS 'App users with authentication and preferences';
COMMENT ON TABLE ayahs IS 'Complete Quran text — Uthmani, Simple, and Normalized versions';
COMMENT ON TABLE words IS 'Word-level breakdown for precise highlighting and tajweed';
COMMENT ON TABLE recitation_sessions IS 'A complete recitation session (multiple ayahs)';
COMMENT ON TABLE recitation_attempts IS 'Single ayah attempt with AI comparison result';
COMMENT ON TABLE mistakes IS 'Granular mistake tracking at word level';
