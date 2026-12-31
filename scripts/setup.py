"""Install locked dependencies and initialize .env using the current Python."""
import hashlib
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def configure(root):
    path = root / ".env"
    if not path.exists():
        with path.open("xb") as output:
            output.write((root / ".env.example").read_bytes())
    original = path.read_bytes()
    text = original.decode("utf-8-sig")
    newline = "\r\n" if "\r\n" in text else "\n"
    for name, default in (
        ("APP_API_KEY", secrets.token_urlsafe(32)),
        ("RAG_SIMILARITY_THRESHOLD", "0.251786"),
        ("GROQ_API_KEY", None),
    ):
        pattern = rf"(?m)^[ \t]*(?:export[ \t]+)?{name}[ \t]*=[ \t]*([^\r\n]*)"
        matches = list(re.finditer(pattern, text))
        if len(matches) > 1:
            raise ValueError(f"Duplicate {name} entries in .env. Keep only one.")
        match = matches[0] if matches else None
        if match and not re.fullmatch(r"""(?:''|"")?[ \t]*(?:#.*)?""", match[1]):
            continue
        if default is None:
            print("Add GROQ_API_KEY to .env before starting the API.")
        elif match:
            comment = match[1].partition("#")[1:]
            suffix = " " + "".join(comment) if comment[0] else ""
            text = text[:match.start(1)] + default + suffix + text[match.end(1):]
        else:
            if text and not text.endswith("\n"):
                text += newline
            text += f"{name}={default}{newline}"
    updated = text.encode("utf-8-sig" if original.startswith(b"\xef\xbb\xbf") else "utf-8")
    if updated != original:
        path.write_bytes(updated)


def install(target):
    if target.is_dir():
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.pop("VIRTUAL_ENV", None)
    env.pop("UV_PROJECT_ENVIRONMENT", None)
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        stage = Path(work)
        for name in ("pyproject.toml", "uv.lock"):
            shutil.copyfile(ROOT / name, stage / name)
        subprocess.run(
            ["uv", "export", "--locked", "--all-extras", "--no-emit-project",
             "--python", sys.executable, "--output-file", "requirements.txt"],
            cwd=stage, env=env, stdout=subprocess.DEVNULL, check=True,
        )
        subprocess.run(
            ["uv", "pip", "install", "--python", sys.executable,
             "--target", str(stage / "packages"), "--no-deps", "--require-hashes",
             "--only-binary", ":all:", "-r", "requirements.txt"],
            cwd=stage, env=env, check=True,
        )
        (stage / "packages").rename(target)


def main():
    if sys.version_info[:2] != (3, 12) or sys.prefix != sys.base_prefix:
        sys.exit("Use py -3.12 scripts/setup.py from a fresh terminal with Python 3.12.")
    digest = hashlib.sha256()
    for name in ("pyproject.toml", "uv.lock"):
        digest.update((ROOT / name).read_bytes())
    target = ROOT / ".rag-data" / "packages" / (sys.platform + "-" + digest.hexdigest()[:16])
    action = sys.argv[1] if len(sys.argv) > 1 else "install"
    if action == "install":
        install(target)
        configure(ROOT)
        print("Setup complete. Run py -3.12 scripts/setup.py test")
        return
    commands = {
        "test": ["pytest", "-q"],
        "preflight": ["ingestion.ingest", "preflight"],
        "ingest": ["ingestion.ingest", "ingest"],
        "evaluate": ["ingestion.ingest", "evaluate"],
        "search": ["ingestion.ingest", "search"],
        "api": ["uvicorn", "app.api:app", "--host", "127.0.0.1", "--port", "8000"],
        "chat": ["streamlit", "run", "legacy/chat.py", "--server.address", "127.0.0.1",
                 "--server.port", "8501"],
    }
    if action not in commands:
        sys.exit("Choose install or " + ", ".join(commands))
    if not target.is_dir():
        sys.exit("Run py -3.12 scripts/setup.py first.")
    env = dict(os.environ, PYTHONPATH=str(target), PYTHONNOUSERSITE="1")
    sys.exit(subprocess.call([sys.executable, "-m", *commands[action], *sys.argv[2:]],
                             cwd=ROOT, env=env))


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
