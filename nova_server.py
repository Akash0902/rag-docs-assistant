"""NOVA web service. The browser never receives the upstream API key."""
import base64
import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import threading
import time
from collections import deque
from contextlib import asynccontextmanager, contextmanager
from pathlib import Path
from typing import Literal

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request, Response
from fastapi.responses import StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, field_validator

PG = os.getenv("DATABASE_URL")
DB = os.getenv("NOVA_DB", "/tmp/nova.sqlite3")
KEY = os.getenv("APP_API_KEY", "")
INVITE = os.getenv("CHAT_ACCESS_KEY", "")
API = os.getenv("RAG_API_ENDPOINT", "http://127.0.0.1:8000/ask")
SESSION = "nova_session"
attempts = deque()
lock = threading.Lock()


@contextmanager
def store():
    if PG:
        import psycopg
        db = psycopg.connect(PG, connect_timeout=6)
    else:
        db = sqlite3.connect(DB, timeout=8)
    try:
        def sql(query, *args):
            return db.execute(query.replace("?", "%s") if PG else query, args)
        yield sql
        db.commit()
    finally:
        db.close()


@asynccontextmanager
async def lifespan(_):
    with store() as q:
        q("CREATE TABLE IF NOT EXISTS people (name TEXT PRIMARY KEY, salt TEXT, digest TEXT)")
        q("CREATE TABLE IF NOT EXISTS sessions (token TEXT PRIMARY KEY, owner TEXT, expiry BIGINT)")
        q("CREATE TABLE IF NOT EXISTS chats (id TEXT PRIMARY KEY, owner TEXT, title TEXT, turns TEXT, updated BIGINT)")
        q("CREATE TABLE IF NOT EXISTS pictures (id TEXT PRIMARY KEY, owner TEXT, chat TEXT, content TEXT)")
        q("CREATE TABLE IF NOT EXISTS render_limits (day BIGINT PRIMARY KEY, used INTEGER)")
        q("CREATE INDEX IF NOT EXISTS chat_owner ON chats(owner,updated)")
    yield


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


@app.middleware("http")
async def browser(request: Request, call_next):
    if request.method not in ("GET", "HEAD") and request.headers.get("x-nova") != "1":
        return Response(status_code=403)
    res = await call_next(request)
    res.headers["Cache-Control"] = "private, no-store"
    res.headers["X-Content-Type-Options"] = "nosniff"
    res.headers["Content-Security-Policy"] = ("default-src 'self'; font-src 'self' data:; img-src 'self' data:; "
        "style-src 'self' 'unsafe-inline'; worker-src 'self' blob:; object-src 'none'; "
        "base-uri 'none'; frame-ancestors 'none'; form-action 'self'")
    return res


def token(request):
    return hashlib.sha256(request.cookies.get(SESSION, "").encode()).hexdigest()


def who(request: Request):
    with store() as q:
        row = q("SELECT owner FROM sessions WHERE token=? AND expiry>?", token(request), int(time.time())).fetchone()
    return row[0] if row else None


def member(request: Request):
    user = who(request)
    if not user:
        raise HTTPException(401, "Please sign in again.")
    return user


@app.get("/_stcore/health")
def health():
    return {"status": "ok"}


@app.get("/nova/me")
def me(request: Request):
    return {"user": who(request), "temporary": not bool(PG) and DB.startswith("/tmp/")}


class Login(BaseModel):
    name: str = Field(pattern=r"^[A-Za-z0-9_.-]{2,32}$")
    password: str = Field(min_length=10, max_length=128)
    invite: str = Field(default="", max_length=256)
    sign_up: bool = Field(default=False, alias="register")


@app.post("/nova/login")
def login(body: Login, request: Request, response: Response):
    now = int(time.time())
    with lock:
        while attempts and attempts[0] <= now - 60:
            attempts.popleft()
        if len(attempts) >= 15:
            raise HTTPException(429, "Too many attempts. Wait one minute.")
        attempts.append(now)
    name = body.name.lower()
    if body.sign_up and (not INVITE or not hmac.compare_digest(body.invite.encode(), INVITE.encode())):
        raise HTTPException(403, "Check the chat access key.")
    with store() as q:
        row = q("SELECT salt,digest FROM people WHERE name=?", name).fetchone()
        salt = row[0] if row else secrets.token_hex(16)
        digest = hashlib.scrypt(body.password.encode(), salt=bytes.fromhex(salt), n=32768,
                                r=8, p=3, maxmem=67108864).hex()
        if body.sign_up:
            if not q("INSERT INTO people VALUES (?,?,?) ON CONFLICT DO NOTHING", name, salt, digest).rowcount:
                raise HTTPException(409, "That username is taken. Sign in or choose another.")
        elif not row or not hmac.compare_digest(digest, row[1]):
            raise HTTPException(401, "Check your username and password.")
        sid = secrets.token_urlsafe(32)
        q("DELETE FROM sessions WHERE expiry<=? OR token=?", now, token(request))
        q("INSERT INTO sessions VALUES (?,?,?)", hashlib.sha256(sid.encode()).hexdigest(), name, now+43200)
    response.set_cookie(SESSION, sid, path="/nova", secure=request.url.hostname not in
                        {"localhost", "127.0.0.1", "testserver"}, httponly=True, samesite="strict", max_age=43200)
    return {"user": name}


@app.post("/nova/logout")
def logout(request: Request, response: Response):
    with store() as q:
        q("DELETE FROM sessions WHERE token=?", token(request))
    response.delete_cookie(SESSION, path="/nova")
    return {"ok": True}


def get_chat(key, user):
    with store() as q:
        row = q("SELECT title,turns,updated FROM chats WHERE id=? AND owner=?", key, user).fetchone()
    if not row:
        raise HTTPException(404, "Conversation unavailable.")
    return {"id": key, "title": row[0], "turns": json.loads(row[1]), "updated": row[2]}


@app.get("/nova/chats")
def chats(user=Depends(member)):
    with store() as q:
        return [{"id": k, "title": t, "updated": u} for k, t, u in
                q("SELECT id,title,updated FROM chats WHERE owner=? ORDER BY updated DESC", user)]


@app.get("/nova/chats/{key}")
def detail(key: str, user=Depends(member)):
    return get_chat(key, user)


class Rename(BaseModel):
    title: str = Field(min_length=1, max_length=90)


@app.patch("/nova/chats/{key}")
def rename(key: str, body: Rename, user=Depends(member)):
    if not body.title.strip():
        raise HTTPException(422, "Enter a title.")
    with store() as q:
        q("UPDATE chats SET title=? WHERE id=? AND owner=?", body.title.strip(), key, user)
    return get_chat(key, user)


@app.delete("/nova/chats/{key}")
def delete(key: str, user=Depends(member)):
    with store() as q:
        q("DELETE FROM chats WHERE id=? AND owner=?", key, user)
        q("DELETE FROM pictures WHERE chat=? AND owner=?", key, user)
    return {"ok": True}



IMAGE_KEY = os.getenv("OPENAI_API_KEY", "").strip()


class Draw(BaseModel):
    prompt: str = Field(min_length=1, max_length=2000)
    chat: str = Field(default="", max_length=64)
    size: Literal["1024x1024", "1536x1024", "1024x1536"] = "1024x1024"


def reserve_image():
    # Atomic across users and workers sharing one database. No automatic retries.
    with store() as q:
        count = q("""INSERT INTO render_limits (day, used) VALUES (?,1)
                     ON CONFLICT(day) DO UPDATE SET used=render_limits.used+1
                     WHERE render_limits.used<5 RETURNING used""", int(time.time()) // 86400).fetchone()
        if not count:
            raise HTTPException(429, "This workspace has used its five daily image attempts. Resets at midnight UTC.")


def render(prompt, size):
    try:
        response = httpx.post(
            "https://api.openai.com/v1/images/generations",
            headers={"Authorization": "Bearer " + IMAGE_KEY},
            json={"model": "gpt-image-2", "prompt": prompt, "size": size,
                  "n": 1, "quality": "low", "output_format": "png"},
            timeout=180, trust_env=False,
        )
        response.raise_for_status()
        result = response.json()["data"][0]["b64_json"]
        if not isinstance(result, str) or len(result) > 24000000:
            raise ValueError
        if not base64.b64decode(result, validate=True).startswith(b"\x89PNG\r\n\x1a\n"):
            raise ValueError
        return result
    except httpx.HTTPStatusError as exc:
        error = {
            400: "The image request was declined. Review your description.",
            401: "Check the server's OpenAI API key.",
            403: "Check GPT Image 2 permissions and organization verification.",
            429: "Check OpenAI billing, credits and rate limits.",
        }.get(exc.response.status_code, "Image service unavailable.")
        raise HTTPException(502, error) from None
    except (httpx.HTTPError, ValueError, KeyError, TypeError, IndexError):
        raise HTTPException(502, "No usable image returned. Check usage before retrying.") from None


@app.get("/nova/images/{key}")
def picture(key: str, user=Depends(member)):
    with store() as q:
        row = q("SELECT content FROM pictures WHERE id=? AND owner=?", key, user).fetchone()
    if not row:
        raise HTTPException(404, "Image unavailable.")
    return Response(base64.b64decode(row[0]), media_type="image/png")


@app.post("/nova/images")
def draw(body: Draw, user=Depends(member)):
    if not IMAGE_KEY:
        raise HTTPException(503, "Image generation needs OPENAI_API_KEY on the server. Chat is still available.")
    prompt = body.prompt.strip()
    if not prompt:
        raise HTTPException(422, "Describe an image first.")
    chat = get_chat(body.chat, user) if body.chat else {
        "id": secrets.token_hex(16), "title": " ".join(prompt.split())[:60], "turns": []}
    if len(chat["turns"]) >= 100:
        raise HTTPException(409, "Start a new conversation first.")
    reserve_image()
    content = render(prompt, body.size)
    key = secrets.token_hex(16)
    chat["turns"].append({"question": prompt, "answer": "Generated image (" + body.size + ")",
                          "size": body.size, "picture": key, "file": ""})
    with store() as q:
        now = time.time_ns()
        turns = json.dumps(chat["turns"])
        if body.chat:
            changed = q("UPDATE chats SET turns=?,updated=? WHERE id=? AND owner=? AND updated=?",
                        turns, now, body.chat, user, chat["updated"]).rowcount
            if not changed:
                raise HTTPException(409, "Conversation changed during generation. Image discarded.")
        else:
            q("INSERT INTO chats VALUES (?,?,?,?,?)", chat["id"], user, chat["title"], turns, now)
        q("INSERT INTO pictures VALUES (?,?,?,?)", key, user, chat["id"], content)
    return get_chat(chat["id"], user)


class Prompt(BaseModel):
    chat: str = Field(default="", max_length=64)
    question: str = Field(min_length=1, max_length=2000)
    engine: Literal["default", "large"] = "default"
    file: str = Field(default="", max_length=256)
    attachment: str = Field(default="", max_length=16000)
    image: str = Field(default="", max_length=3000000)

    @field_validator("image")
    @classmethod
    def validate_image(cls, value):
        if value:
            prefix = "data:image/jpeg;base64,"
            if not value.startswith(prefix):
                raise ValueError("Expected a JPEG upload.")
            raw = base64.b64decode(value[len(prefix):], validate=True)
            if not raw.startswith(b"\xff\xd8\xff") or not raw.endswith(b"\xff\xd9"):
                raise ValueError("Invalid JPEG data.")
        return value

    retry: bool = False


def event(**fields):
    return json.dumps(fields) + "\n"


@app.post("/nova/respond")
def respond(body: Prompt, user=Depends(member)):
    if not KEY:
        raise HTTPException(503, "Configure the API connection.")
    if body.image and (body.attachment or body.retry):
        raise HTTPException(422, "Send one image with a new message.")
    question = body.question.strip()
    if not question:
        raise HTTPException(422, "Enter a question.")
    chat = get_chat(body.chat, user) if body.chat else {
        "id": secrets.token_hex(16), "title": " ".join(question.split())[:60], "turns": []}
    turns = chat["turns"]
    if body.retry:
        if not turns or turns[-1]["question"] != question or turns[-1].get("file") or turns[-1].get("picture"):
            raise HTTPException(409, "Please resend the question and any attachment.")
        turns.pop()
    if len(turns) >= 100:
        raise HTTPException(409, "Please start a new chat after 100 replies.")
    data = {"mode": "chat", "stream": True, "question": question, "engine": body.engine,
            "attachment": body.attachment, "image": body.image, "history": [
                {"question": t["question"], "answer": t["answer"][:2400]} for t in turns[-3:]]}

    def stream():
        answer = ""
        try:
            with httpx.stream("POST", API, headers={"X-API-Key": KEY}, json=data,
                              timeout=75, trust_env=False) as upstream:
                if upstream.status_code != 200:
                    yield event(error={429: "Ten requests per minute. Try again shortly.",
                                       401: "Check the internal API key.",
                                       422: "Check the question and attachment length."}.get(
                                           upstream.status_code, "API unavailable. Please retry."))
                    return
                for line in upstream.iter_lines():
                    if not line:
                        continue
                    chunk = json.loads(line)
                    if chunk.get("error"):
                        yield event(error=chunk["error"])
                        return
                    if chunk.get("done") and answer.strip():
                        break
                    if chunk.get("text"):
                        answer += chunk["text"]
                        yield event(text=chunk["text"])
                else:
                    yield event(error="Response interrupted. Retry the question.")
                    return
        except (httpx.HTTPError, ValueError):
            yield event(error="Could not complete this response.")
            return
        turns.append(dict(question=question, answer=answer, engine=body.engine, vision=bool(body.image),
                          file=body.file or ("image.jpg" if body.image else "")))
        now = time.time_ns()
        try:
            with store() as q:
                if body.chat:
                    changed = q("UPDATE chats SET turns=?,updated=? WHERE id=? AND owner=? AND updated=?",
                                json.dumps(turns), now, body.chat, user, chat["updated"]).rowcount
                    if not changed:
                        yield event(error="This conversation changed in another tab. Reopen it.")
                        return
                else:
                    q("INSERT INTO chats VALUES (?,?,?,?,?)", chat["id"], user, chat["title"], json.dumps(turns), now)
        except Exception:
            yield event(error="Storage unavailable. Your reply could not be saved.")
            return
        yield event(done=True, id=chat["id"], title=chat["title"])

    return StreamingResponse(stream(), media_type="application/x-ndjson", headers={"X-Accel-Buffering": "no"})


app.mount("/", StaticFiles(directory=Path(__file__).parent / "web/dist", html=True, check_dir=False))
