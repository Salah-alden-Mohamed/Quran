"""
=================================================================
QURAN AI — PRODUCTION FastAPI v2
=================================================================
Upgrades over v1:
  • Full 114-surah dataset (QuranStore, in-process)
  • WebSocket /ws/recitation/live  (real-time streaming)
  • Multi-layer engine v2  (Exact + Fuzzy + Phonetic + DP)
  • STT post-processing corrector
  • In-process LRU cache (QuranCache)
  • almost_correct status + per-word confidence
  • Smart adaptive feedback
  • DB schema upgrade columns (latency_ms, confidence_score)
=================================================================
"""

import os, sys, time, uuid, asyncio, json
from pathlib import Path
from typing import Optional, Dict, List, Any
from datetime import datetime

# ── path setup ───────────────────────────────────────────────────────
sys.path.insert(0, str(Path(__file__).parent))

from fastapi import (FastAPI, UploadFile, File, Form, HTTPException,
                     WebSocket, WebSocketDisconnect, BackgroundTasks)
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, HTMLResponse, FileResponse
from pydantic import BaseModel, Field

# ── internal imports ─────────────────────────────────────────────────
from core.quran_store    import quran_store
from core.engine_v2      import QuranComparisonEngineV2, engine_v2
from core.stt_corrector  import stt_corrector
from core.cache          import cache

# STT service (unchanged from v1)
import io, importlib.util
_stt_path = Path(__file__).parent / "services" / "stt_service.py"
spec = importlib.util.spec_from_file_location("stt_service", _stt_path)
_stt_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(_stt_mod)
stt_service = _stt_mod.stt_service

# ── app ───────────────────────────────────────────────────────────────
app = FastAPI(
    title="Quran AI API — v2 Production",
    description="Real-time Quran recitation, memorisation & AI correction — 114 surahs",
    version="2.0.0",
    docs_url="/docs",
    redoc_url="/redoc",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# in-memory session / progress store (swap to PostgreSQL in prod)
_sessions:  Dict[str, dict] = {}
_progress:  Dict[str, dict] = {}
_ws_clients: Dict[str, WebSocket] = {}

# ── startup ───────────────────────────────────────────────────────────
@app.on_event("startup")
async def startup():
    quran_store.load()
    v = quran_store.verify()
    print(f"✅ QuranStore loaded — {v['surahs']} surahs / {v['ayahs']} ayahs")


# ─────────────────────────────────────────────────────────────────────
# PYDANTIC MODELS
# ─────────────────────────────────────────────────────────────────────

class ReciteTextReq(BaseModel):
    surah_number: int = Field(..., ge=1, le=114)
    ayah_number:  int = Field(..., ge=1)
    user_text:    str
    session_id:   Optional[str] = None

class HintReq(BaseModel):
    surah_number:  int
    ayah_number:   int
    word_position: int

class SessionReq(BaseModel):
    surah_number: int
    ayah_start:   int
    ayah_end:     int
    mode:         str = "recitation"

class ProgressUpdateReq(BaseModel):
    user_id:      str = "demo"
    surah_number: int
    ayah_number:  int
    accuracy:     float
    status:       str = "in_progress"


# ─────────────────────────────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────────────────────────────

async def _get_ayah_cached(surah: int, ayah: int) -> Optional[dict]:
    hit = await cache.get_ayah(surah, ayah)
    if hit:
        return hit
    data = quran_store.get_ayah(surah, ayah)
    if data:
        await cache.set_ayah(surah, ayah, data)
    return data


def _build_response(result, user_text: str,
                    processing_ms: int, session_id: Optional[str]) -> dict:
    d = result.to_dict()
    d["processing_ms"] = processing_ms
    d["session_id"]    = session_id
    return {"status": "success", "data": d}


# ─────────────────────────────────────────────────────────────────────
# SYSTEM
# ─────────────────────────────────────────────────────────────────────

@app.get("/health", tags=["System"])
async def health():
    stt_st = await stt_service.health_check()
    return {
        "status":    "healthy",
        "version":   "2.0.0",
        "timestamp": datetime.utcnow().isoformat(),
        "quran":     quran_store.verify(),
        "cache":     cache.stats(),
        "stt":       stt_st,
    }


@app.get("/", response_class=HTMLResponse, tags=["System"])
async def root():
    return """<!DOCTYPE html>
<html><head><title>Quran AI v2</title></head>
<body style="font-family:Arial;max-width:800px;margin:40px auto;background:#0d1117;color:#e6edf3;padding:20px">
<h1>🕌 Quran Recitation AI — v2 Production</h1>
<ul>
  <li>✅ 114 Surahs / 6,236 Ayahs / 82,456 Words loaded</li>
  <li>✅ Multi-layer Engine (Exact + Fuzzy + Phonetic + DP)</li>
  <li>✅ WebSocket real-time streaming</li>
  <li>✅ STT post-processing corrector</li>
  <li>✅ Smart adaptive feedback (almost_correct status)</li>
</ul>
<a href="/docs" style="background:#2E7D32;color:white;padding:10px 20px;text-decoration:none;border-radius:5px;margin-right:10px">API Docs</a>
<a href="/demo" style="background:#1565C0;color:white;padding:10px 20px;text-decoration:none;border-radius:5px">Live Demo</a>
</body></html>"""


@app.get("/demo", response_class=FileResponse, tags=["System"])
async def demo():
    p = Path(__file__).parent.parent / "demo_web" / "index_v2.html"
    if p.exists():
        return FileResponse(p)
    # fallback to v1 demo
    p1 = Path(__file__).parent.parent / "demo_web" / "index.html"
    return FileResponse(p1)


# ─────────────────────────────────────────────────────────────────────
# QURAN DATA
# ─────────────────────────────────────────────────────────────────────

@app.get("/api/v2/quran/surahs", tags=["Quran"])
async def get_surah_list():
    return {"status": "success",
            "count": quran_store.total_surahs,
            "data":  quran_store.get_surah_list()}


@app.get("/api/v2/quran/surah/{n}", tags=["Quran"])
async def get_surah(n: int):
    if n < 1 or n > 114:
        raise HTTPException(400, "Surah 1-114")
    cached = await cache.get_surah(n)
    if cached:
        return {"status": "success", "data": cached, "cached": True}
    data = quran_store.get_surah(n)
    if not data:
        raise HTTPException(404, f"Surah {n} not found")
    await cache.set_surah(n, data)
    return {"status": "success", "data": data, "cached": False}


@app.get("/api/v2/quran/ayah/{s}/{a}", tags=["Quran"])
async def get_ayah(s: int, a: int):
    data = await _get_ayah_cached(s, a)
    if not data:
        raise HTTPException(404, f"Ayah {s}:{a} not found")
    return {"status": "success", "data": data}


@app.get("/api/v2/quran/page/{page}", tags=["Quran"])
async def get_page(page: int):
    if page < 1 or page > 604:
        raise HTTPException(400, "Page 1-604")
    ayahs = quran_store.get_page(page)
    return {"status": "success", "page": page,
            "count": len(ayahs), "data": ayahs}


@app.get("/api/v2/quran/search", tags=["Quran"])
async def search(q: str, limit: int = 20):
    if len(q) < 2:
        raise HTTPException(400, "Query too short")
    from core.engine_v2 import ArabicNormalizerV2
    q_norm = ArabicNormalizerV2().normalize(q)
    results = quran_store.search(q_norm, limit)
    return {"status": "success", "query": q,
            "count": len(results), "data": results}


@app.get("/api/v2/quran/verify", tags=["Quran"])
async def verify_dataset():
    v = quran_store.verify()
    assert v["surahs"] == 114
    assert v["ayahs"]  == 6236
    return {"status": "success", "verification": v,
            "message": "✅ All 114 surahs and 6236 ayahs verified"}


# ─────────────────────────────────────────────────────────────────────
# RECITATION  — HTTP endpoints
# ─────────────────────────────────────────────────────────────────────

@app.post("/api/v2/recitation/audio", tags=["Recitation"])
async def recite_audio(
    surah_number: int       = Form(...),
    ayah_number:  int       = Form(...),
    audio:        UploadFile = File(...),
    session_id:   Optional[str] = Form(None),
):
    """Submit audio → Whisper STT → correction → multi-layer compare."""
    t0 = time.time()

    ayah = await _get_ayah_cached(surah_number, ayah_number)
    if not ayah:
        raise HTTPException(404, f"Ayah {surah_number}:{ayah_number} not found")

    audio_bytes = await audio.read()
    if not audio_bytes:
        raise HTTPException(400, "Empty audio")

    # STT
    ref_words_norm = quran_store.get_ayah_words_normalized(surah_number, ayah_number)
    stt_result = await stt_service.transcribe_audio(
        audio_bytes=audio_bytes,
        filename=audio.filename or "audio.webm",
        language="ar",
    )
    raw_text = stt_result.get("text", "").strip()

    # Correction pass
    corrected = stt_corrector.correct(raw_text, ref_words_norm)
    corrected_text = corrected["corrected"]

    # Compare
    result = engine_v2.compare(
        ayah_text          = ayah["text"],
        user_text          = raw_text,
        ayah_words_uthmani = ayah.get("words"),
        ayah_words_norm    = ref_words_norm,
        surah_number       = surah_number,
        ayah_number        = ayah_number,
        corrected_text     = corrected_text,
        processing_ms      = int((time.time() - t0) * 1000),
    )

    _track_attempt(session_id, surah_number, ayah_number, result)
    return _build_response(result, raw_text, int((time.time()-t0)*1000), session_id)


@app.post("/api/v2/recitation/text", tags=["Recitation"])
async def recite_text(req: ReciteTextReq):
    """Submit text → correction → multi-layer compare (no STT)."""
    t0 = time.time()

    ayah = await _get_ayah_cached(req.surah_number, req.ayah_number)
    if not ayah:
        raise HTTPException(404, f"Ayah {req.surah_number}:{req.ayah_number} not found")

    ref_words_norm = quran_store.get_ayah_words_normalized(
        req.surah_number, req.ayah_number)

    corrected = stt_corrector.correct(req.user_text, ref_words_norm)
    corrected_text = corrected["corrected"]

    result = engine_v2.compare(
        ayah_text          = ayah["text"],
        user_text          = req.user_text,
        ayah_words_uthmani = ayah.get("words"),
        ayah_words_norm    = ref_words_norm,
        surah_number       = req.surah_number,
        ayah_number        = req.ayah_number,
        corrected_text     = corrected_text,
        processing_ms      = int((time.time() - t0) * 1000),
    )

    _track_attempt(req.session_id, req.surah_number, req.ayah_number, result)
    ms = int((time.time() - t0) * 1000)
    return _build_response(result, req.user_text, ms, req.session_id)


@app.post("/api/v2/recitation/hint", tags=["Recitation"])
async def get_hint(req: HintReq):
    ayah = await _get_ayah_cached(req.surah_number, req.ayah_number)
    if not ayah:
        raise HTTPException(404)
    words = ayah.get("words", ayah["text"].split())
    if req.word_position < 1 or req.word_position > len(words):
        raise HTTPException(400, f"Position out of range 1-{len(words)}")
    return {
        "status":        "success",
        "hint":          words[req.word_position - 1],
        "position":      req.word_position,
        "total_words":   len(words),
        "full_ayah":     ayah["text"],
        "surah_number":  req.surah_number,
        "ayah_number":   req.ayah_number,
    }


# ─────────────────────────────────────────────────────────────────────
# WEBSOCKET — Real-time streaming recitation
# ─────────────────────────────────────────────────────────────────────

@app.websocket("/ws/recitation/live")
async def ws_recitation_live(ws: WebSocket):
    """
    Real-time recitation WebSocket.

    Client sends:
      { "type": "init",  "surah": 1, "ayah": 1 }
      { "type": "text",  "text": "..." }           ← partial STT chunk
      { "type": "audio", "data": "<base64>" }      ← audio chunk (future)
      { "type": "done" }                           ← end session

    Server responds every chunk with:
      { "type": "partial", "words": [...], "current_position": N }
      { "type": "final",   ...full result... }
      { "type": "error",   "message": "..." }
    """
    await ws.accept()
    client_id = str(uuid.uuid4())[:8]
    _ws_clients[client_id] = ws

    ayah_data:       Optional[dict] = None
    ref_words_norm:  List[str]      = []
    ref_words_disp:  List[str]      = []
    surah_n = ayah_n = 0

    try:
        while True:
            raw = await ws.receive_text()
            msg = json.loads(raw)
            mtype = msg.get("type")

            # ── init ──────────────────────────────────────────────────
            if mtype == "init":
                surah_n = int(msg.get("surah", 1))
                ayah_n  = int(msg.get("ayah",  1))
                ayah_data = await _get_ayah_cached(surah_n, ayah_n)
                if not ayah_data:
                    await ws.send_json({
                        "type": "error",
                        "message": f"Ayah {surah_n}:{ayah_n} not found"
                    })
                    continue
                ref_words_norm = quran_store.get_ayah_words_normalized(surah_n, ayah_n)
                ref_words_disp = ayah_data.get("words", ayah_data["text"].split())
                await ws.send_json({
                    "type":        "ready",
                    "surah":       surah_n,
                    "ayah":        ayah_n,
                    "total_words": len(ref_words_disp),
                    "ayah_text":   ayah_data["text"],
                })

            # ── partial text chunk (incremental STT) ──────────────────
            elif mtype == "text":
                if not ayah_data:
                    await ws.send_json({"type":"error","message":"Call init first"})
                    continue

                partial_text = msg.get("text", "").strip()
                if not partial_text:
                    continue

                from core.engine_v2 import ArabicNormalizerV2
                norm = ArabicNormalizerV2()
                partial_hyp = norm.tokenize(partial_text)

                # fast partial compare (no DP — O(n) scan)
                partial_result = engine_v2.compare_partial(
                    ayah_words_norm     = ref_words_norm,
                    ayah_words_uthmani  = ref_words_disp,
                    partial_hyp_words   = partial_hyp,
                    surah_number        = surah_n,
                    ayah_number         = ayah_n,
                )

                await ws.send_json({
                    "type":    "partial",
                    **partial_result,
                    "ayah_text": ayah_data["text"],
                })

            # ── final submission ───────────────────────────────────────
            elif mtype == "done":
                if not ayah_data:
                    await ws.send_json({"type":"error","message":"Call init first"})
                    continue

                final_text  = msg.get("text", "")
                corrected   = stt_corrector.correct(final_text, ref_words_norm)
                t0 = time.time()

                result = engine_v2.compare(
                    ayah_text          = ayah_data["text"],
                    user_text          = final_text,
                    ayah_words_uthmani = ref_words_disp,
                    ayah_words_norm    = ref_words_norm,
                    surah_number       = surah_n,
                    ayah_number        = ayah_n,
                    corrected_text     = corrected["corrected"],
                    processing_ms      = int((time.time()-t0)*1000),
                )

                await ws.send_json({
                    "type":   "final",
                    **result.to_dict(),
                })

            # ── ping ──────────────────────────────────────────────────
            elif mtype == "ping":
                await ws.send_json({"type": "pong",
                                    "ts": datetime.utcnow().isoformat()})

    except WebSocketDisconnect:
        pass
    except Exception as e:
        try:
            await ws.send_json({"type": "error", "message": str(e)})
        except Exception:
            pass
    finally:
        _ws_clients.pop(client_id, None)


# ─────────────────────────────────────────────────────────────────────
# SESSIONS
# ─────────────────────────────────────────────────────────────────────

@app.post("/api/v2/session/create", tags=["Sessions"])
async def create_session(req: SessionReq):
    sid = str(uuid.uuid4())
    sess = {
        "session_id":   sid,
        "surah_number": req.surah_number,
        "ayah_start":   req.ayah_start,
        "ayah_end":     req.ayah_end,
        "mode":         req.mode,
        "created_at":   datetime.utcnow().isoformat(),
        "attempts":     [],
        "accuracy_log": [],
    }
    await cache.set_session(sid, sess)
    return {"status": "success", "data": sess}


@app.get("/api/v2/session/{sid}", tags=["Sessions"])
async def get_session(sid: str):
    sess = await cache.get_session(sid)
    if not sess:
        raise HTTPException(404)
    return {"status": "success", "data": sess}


# ─────────────────────────────────────────────────────────────────────
# PROGRESS
# ─────────────────────────────────────────────────────────────────────

@app.get("/api/v2/progress/surah/{n}", tags=["Progress"])
async def surah_progress(n: int, user_id: str = "demo"):
    surah = quran_store.get_surah(n)
    if not surah:
        raise HTTPException(404)
    key  = f"{user_id}_{n}"
    prog = _progress.get(key, {})
    total    = surah["numberOfAyahs"]
    memorised = sum(1 for v in prog.values() if v.get("status") == "memorized")
    return {
        "status":    "success",
        "surah":     n,
        "total":     total,
        "memorised": memorised,
        "pct":       round(memorised / total * 100, 1) if total else 0,
        "detail":    prog,
    }


@app.post("/api/v2/progress/update", tags=["Progress"])
async def update_progress(req: ProgressUpdateReq):
    key = f"{req.user_id}_{req.surah_number}"
    if key not in _progress:
        _progress[key] = {}
    cur  = _progress[key].get(str(req.ayah_number), {})
    best = max(cur.get("best_accuracy", 0), req.accuracy)
    cnt  = cur.get("attempts", 0) + 1
    status = "memorized" if best >= 95 and cnt >= 3 else req.status
    _progress[key][str(req.ayah_number)] = {
        "status":        status,
        "best_accuracy": round(best, 2),
        "attempts":      cnt,
        "last_practiced": datetime.utcnow().isoformat(),
    }
    return {"status":"success","best_accuracy":best,"new_status":status}


# ─────────────────────────────────────────────────────────────────────
# ANALYTICS
# ─────────────────────────────────────────────────────────────────────

@app.get("/api/v2/analytics/mistakes/{user_id}", tags=["Analytics"])
async def common_mistakes(user_id: str):
    # Aggregate from session attempts stored in cache (in-memory)
    mistakes = []
    for sid, sess in list(_sessions.items())[:50]:
        for att in sess.get("attempts", []):
            for w in att.get("wrong_words", []):
                mistakes.append({
                    "surah":     att.get("surah"),
                    "ayah":      att.get("ayah"),
                    "word":      w.get("correct"),
                    "said":      w.get("said"),
                    "sim":       w.get("similarity"),
                })
    return {"status": "success", "user_id": user_id,
            "mistakes": mistakes[:20]}


@app.get("/api/v2/stt/status", tags=["System"])
async def stt_status():
    return await stt_service.health_check()


@app.get("/api/v2/cache/stats", tags=["System"])
async def cache_stats():
    return {"status": "success", "cache": cache.stats()}


# ─────────────────────────────────────────────────────────────────────
# v1 COMPATIBILITY SHIMS  (keep old URLs working)
# ─────────────────────────────────────────────────────────────────────

@app.get("/api/v1/quran/surahs",   tags=["v1-compat"])
async def v1_surah_list(): return await get_surah_list()

@app.get("/api/v1/quran/surah/{n}", tags=["v1-compat"])
async def v1_surah(n: int): return await get_surah(n)

@app.get("/api/v1/quran/ayah/{s}/{a}", tags=["v1-compat"])
async def v1_ayah(s: int, a: int): return await get_ayah(s, a)

@app.post("/api/v1/recitation/text", tags=["v1-compat"])
async def v1_recite_text(req: ReciteTextReq): return await recite_text(req)

@app.post("/api/v1/recitation/audio", tags=["v1-compat"])
async def v1_recite_audio(
    surah_number: int = Form(...), ayah_number: int = Form(...),
    audio: UploadFile = File(...), session_id: Optional[str] = Form(None)):
    return await recite_audio(surah_number, ayah_number, audio, session_id)

@app.post("/api/v1/recitation/hint", tags=["v1-compat"])
async def v1_hint(req: HintReq): return await get_hint(req)

@app.post("/api/v1/session/create", tags=["v1-compat"])
async def v1_session(req: SessionReq): return await create_session(req)


# ─────────────────────────────────────────────────────────────────────
# INTERNAL HELPERS
# ─────────────────────────────────────────────────────────────────────

def _track_attempt(sid, surah, ayah, result):
    if sid:
        if sid not in _sessions:
            _sessions[sid] = {"attempts": []}
        _sessions[sid]["attempts"].append({
            "surah":       surah,
            "ayah":        ayah,
            "accuracy":    result.accuracy_score,
            "wrong_words": result.wrong,
            "ts":          datetime.utcnow().isoformat(),
        })


# ─────────────────────────────────────────────────────────────────────
# ENTRY POINT
# ─────────────────────────────────────────────────────────────────────

if __name__ == "__main__":
    import uvicorn
    print("🕌 Quran AI v2 starting...")
    uvicorn.run("main_v2:app", host="0.0.0.0", port=8000,
                reload=False, log_level="info")
