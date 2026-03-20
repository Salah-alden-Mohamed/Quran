#!/usr/bin/env python3
"""
=================================================================
QURAN AI — Production Server Startup Script  v2.1
=================================================================
Run:
    python server.py               # default port 8000
    python server.py --port 8080   # custom port
    python server.py --reload      # dev mode with hot reload
    python server.py --verify      # run verification tests only

Features:
  • Pre-flight checks (dataset, modules, dependencies)
  • Coloured startup banner
  • Full endpoint verification after launch
  • WebSocket smoke test
  • Graceful shutdown handler
=================================================================
"""

import sys
import os
import argparse
import time
import json
import asyncio
import subprocess
import signal
from pathlib import Path

# ── ensure backend is on path ────────────────────────────────────────
BACKEND = Path(__file__).parent / "quran_app" / "backend"
sys.path.insert(0, str(BACKEND))

# ─────────────────────────────────────────────────────────────────────
# ANSI colours
# ─────────────────────────────────────────────────────────────────────
G  = "\033[92m"   # green
Y  = "\033[93m"   # yellow
R  = "\033[91m"   # red
B  = "\033[94m"   # blue
C  = "\033[96m"   # cyan
W  = "\033[97m"   # white bold
D  = "\033[2m"    # dim
RE = "\033[0m"    # reset


def ok(msg):   print(f"{G}  ✅  {msg}{RE}")
def warn(msg): print(f"{Y}  ⚠️   {msg}{RE}")
def err(msg):  print(f"{R}  ❌  {msg}{RE}")
def info(msg): print(f"{B}  ℹ️   {msg}{RE}")
def head(msg): print(f"\n{C}{W}{msg}{RE}")


# ─────────────────────────────────────────────────────────────────────
# BANNER
# ─────────────────────────────────────────────────────────────────────

BANNER = f"""
{C}{'═'*62}
{W}    ┌─────────────────────────────────────────────────┐
    │   📖  Quran AI Recitation System  v2.1           │
    │   Real-time WebSocket · 114 Surahs · 6236 Ayahs  │
    │   4-Layer Engine · STT Corrector · Smart Feedback │
    └─────────────────────────────────────────────────┘{RE}
{C}{'═'*62}{RE}
"""


# ─────────────────────────────────────────────────────────────────────
# PRE-FLIGHT CHECKS
# ─────────────────────────────────────────────────────────────────────

def preflight():
    head("🔍 Pre-flight Checks")
    all_ok = True

    # 1. Dataset
    data_file = BACKEND / "data" / "quran" / "quran_enriched.json"
    if data_file.exists():
        size_mb = data_file.stat().st_size / 1_000_000
        ok(f"Quran dataset found ({size_mb:.1f} MB)")
    else:
        err("quran_enriched.json NOT FOUND — run download script first")
        all_ok = False

    # 2. Core modules
    modules = [
        ("core.quran_store",   "QuranStore"),
        ("core.engine_v2",     "QuranComparisonEngineV2"),
        ("core.stt_corrector", "QuranSTTCorrector"),
        ("core.cache",         "QuranCache"),
        ("core.ws_session",    "WebSocketSessionManager"),
    ]
    for mod, cls in modules:
        try:
            m = __import__(mod, fromlist=[cls])
            getattr(m, cls)
            ok(f"{mod}.{cls}")
        except Exception as e:
            err(f"{mod}: {e}")
            all_ok = False

    # 3. FastAPI app
    try:
        from app import app
        route_count = len([r for r in app.routes if hasattr(r, 'path')])
        ok(f"FastAPI app loaded — {route_count} routes")
    except Exception as e:
        err(f"FastAPI app import failed: {e}")
        all_ok = False

    # 4. QuranStore data integrity
    try:
        from core.quran_store import quran_store
        quran_store.load()
        v = quran_store.verify()
        ok(f"QuranStore: {v['surahs']} surahs / {v['ayahs']} ayahs")
    except AssertionError as e:
        err(f"Dataset integrity: {e}")
        all_ok = False

    # 5. Engine smoke test
    try:
        from core.engine_v2 import engine_v2
        r = engine_v2.compare(
            ayah_text="بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ",
            user_text="بسم الله الرحمن الرحيم",
            surah_number=1, ayah_number=1,
        )
        ok(f"Engine v2 smoke test: {r.accuracy_score:.0f}% ({r.correct_count}/{r.total_words} words)")
    except Exception as e:
        err(f"Engine smoke test failed: {e}")
        all_ok = False

    # 6. STT corrector
    try:
        from core.stt_corrector import stt_corrector
        r = stt_corrector.correct("الحمد لله رب العلمين",
                                   ["الحمد","لله","رب","العالمين"])
        ok(f"STT corrector: '{r['original']}' → '{r['corrected']}'")
    except Exception as e:
        err(f"STT corrector: {e}")
        all_ok = False

    # 7. Optional: OpenAI key
    if os.getenv("OPENAI_API_KEY"):
        ok("OPENAI_API_KEY set — Whisper STT enabled")
    else:
        warn("OPENAI_API_KEY not set — STT runs in mock mode")

    # 8. Optional: Redis
    if os.getenv("REDIS_URL"):
        ok("REDIS_URL set — external Redis cache enabled")
    else:
        info("No REDIS_URL — using in-process LRU cache (production: set REDIS_URL)")

    return all_ok


# ─────────────────────────────────────────────────────────────────────
# ENDPOINT VERIFICATION  (after server starts)
# ─────────────────────────────────────────────────────────────────────

def verify_endpoints(host: str, port: int):
    import urllib.request
    import urllib.error
    base = f"http://{host}:{port}"

    head("🧪 Endpoint Verification")

    tests = [
        ("GET",  "/health",                         None),
        ("GET",  "/api/v2/quran/surahs",             None),
        ("GET",  "/api/v2/quran/surah/1",            None),
        ("GET",  "/api/v2/quran/ayah/1/1",           None),
        ("POST", "/api/v2/recitation/text",
            {"surah_number":1,"ayah_number":1,"user_text":"بسم الله الرحمن الرحيم"}),
        ("POST", "/api/v2/recitation/hint",
            {"surah_number":1,"ayah_number":5,"word_position":2}),
        ("POST", "/api/v2/recitation/partial",
            {"surah_number":1,"ayah_number":1,"user_text":"بسم الله"}),
        ("POST", "/api/v2/session/create",
            {"surah_number":1,"ayah_start":1,"ayah_end":7,"mode":"recitation"}),
        ("GET",  "/api/v2/stt/status",               None),
        ("GET",  "/demo",                            None),
    ]

    passed = failed = 0
    for method, path, body in tests:
        url = base + path
        try:
            if method == "POST":
                data = json.dumps(body).encode()
                req  = urllib.request.Request(url, data=data,
                                              headers={"Content-Type":"application/json"})
            else:
                req = urllib.request.Request(url)
            with urllib.request.urlopen(req, timeout=5) as resp:
                raw = resp.read()
                try:    d = json.loads(raw)
                except: d = {}
                # quick result summary
                if path == "/api/v2/recitation/text":
                    detail = f"score={d.get('accuracy_score',0)}%"
                elif path == "/api/v2/recitation/hint":
                    detail = f"hint={d.get('hint_word','')}"
                elif path == "/api/v2/quran/surahs":
                    detail = f"total={d.get('total',0)}"
                elif path == "/health":
                    detail = f"status={d.get('status','')}"
                else:
                    detail = f"{len(raw)} bytes"
                ok(f"{method:4} {path:<40} {detail}")
                passed += 1
        except Exception as e:
            err(f"{method:4} {path:<40} FAILED: {e}")
            failed += 1

    print()
    if failed == 0:
        ok(f"All {passed} endpoints passed ✅")
    else:
        warn(f"{passed} passed, {failed} failed")
    return failed == 0


def verify_websocket(host: str, port: int):
    """Quick WebSocket smoke test."""
    head("🔌 WebSocket Verification")
    try:
        import websockets as _ws_lib  # noqa
    except ImportError:
        warn("websockets package not installed — skipping WS test")
        return True

    async def _run():
        uri = f"ws://{host}:{port}/ws/recitation/live"
        try:
            import websockets
            async with websockets.connect(uri, open_timeout=5) as ws:
                await ws.send(json.dumps({"type":"start","surah":1,"ayah":1}))
                msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                assert msg["type"] == "ready"
                ok(f"WebSocket /ws/recitation/live  →  ready  total_words={msg['total_words']}")

                await ws.send(json.dumps({"type":"text_chunk","text":"بسم الله"}))
                msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                assert msg["type"] == "partial"
                ok(f"WebSocket partial update       →  pos={msg['current_position']}/{msg['total_words']}")

                await ws.send(json.dumps({"type":"end"}))
                result = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                assert result["type"] == "result"
                ok(f"WebSocket full result          →  score={result['accuracy_score']}%")
                return True
        except Exception as e:
            err(f"WebSocket test failed: {e}")
            return False

    return asyncio.run(_run())


# ─────────────────────────────────────────────────────────────────────
# MAIN
# ─────────────────────────────────────────────────────────────────────

def parse_args():
    p = argparse.ArgumentParser(description="Quran AI Server v2.1")
    p.add_argument("--host",   default="0.0.0.0",  help="Bind host")
    p.add_argument("--port",   default=8000, type=int, help="Bind port")
    p.add_argument("--reload", action="store_true", help="Enable hot reload (dev)")
    p.add_argument("--verify", action="store_true", help="Run verification only")
    p.add_argument("--workers", default=1, type=int, help="Uvicorn worker count")
    return p.parse_args()


def main():
    args = parse_args()
    print(BANNER)

    # ── verify-only mode ────────────────────────────────────────────────
    if args.verify:
        host = "localhost" if args.host == "0.0.0.0" else args.host
        ok_http = verify_endpoints(host, args.port)
        ok_ws   = verify_websocket(host, args.port)
        sys.exit(0 if (ok_http and ok_ws) else 1)

    # ── pre-flight ──────────────────────────────────────────────────────
    if not preflight():
        err("Pre-flight checks FAILED — fix errors above and retry")
        sys.exit(1)

    head("🚀 Starting Server")
    info(f"Host:    {args.host}:{args.port}")
    info(f"Demo:    http://localhost:{args.port}/demo")
    info(f"Docs:    http://localhost:{args.port}/docs")
    info(f"WS:      ws://localhost:{args.port}/ws/recitation/live")
    info(f"Health:  http://localhost:{args.port}/health")
    info(f"Reload:  {'yes (dev)' if args.reload else 'no (prod)'}")
    print()

    # ── launch uvicorn ───────────────────────────────────────────────────
    import uvicorn
    config = uvicorn.Config(
        "app:app",
        host=args.host,
        port=args.port,
        reload=args.reload,
        workers=1 if args.reload else args.workers,
        log_level="info",
        ws_ping_interval=20,
        ws_ping_timeout=30,
        app_dir=str(BACKEND),
    )
    server = uvicorn.Server(config)

    def _handle_signal(sig, _):
        head("⛔ Shutdown signal received — stopping gracefully…")
        server.should_exit = True

    signal.signal(signal.SIGINT,  _handle_signal)
    signal.signal(signal.SIGTERM, _handle_signal)

    server.run()
    head("👋 Server stopped.")


if __name__ == "__main__":
    main()
