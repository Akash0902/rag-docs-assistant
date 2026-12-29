"""Compare the runner resolver with two public resolvers during a temporary preview."""
import json
import os
import re
import socket
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def resolve(host, provider):
    try:
        if provider == "runner":
            return "OK" if socket.getaddrinfo(host, 443) else "empty"
        endpoint = {"google": "https://dns.google/resolve",
                    "cloudflare": "https://cloudflare-dns.com/dns-query"}[provider]
        req = Request(f"{endpoint}?name={host}&type=A", headers={"Accept": "application/dns-json"})
        with build_opener(NoRedirect()).open(req, timeout=5) as res:
            data = json.load(res)
        code = data["Status"]
        if code:
            return {3: "NXDOMAIN", 2: "SERVFAIL"}.get(code, f"rcode-{code}")
        return "OK" if any(a["type"] == 1 for a in data.get("Answer", [])) else "no-A"
    except Exception as exc:
        return type(exc).__name__


def edge(url):
    try:
        with build_opener(NoRedirect()).open(url + "/", timeout=6) as res:
            return str(res.status)
    except HTTPError as exc:
        with exc:
            if exc.code == 401 and exc.headers.get("WWW-Authenticate") == 'Basic realm="RAG preview"':
                return "401-gateway"
            return str(exc.code)
    except OSError as exc:
        return type(getattr(exc, "reason", exc)).__name__


def compare(log):
    # Reproduce the old first-match extraction independently of the startup box.
    old = next((u for u in re.findall(r"https://[a-z0-9-]+\.trycloudflare\.com", log)
                if u.split("/")[2].split(".")[0] not in {"api", "login"}), "")
    lines = log.splitlines()
    for i, line in enumerate(lines):
        if "quick tunnel has been created!" in line.lower():
            for row in lines[i + 1:i + 4]:
                found = re.search(r"https://[a-z0-9-]{1,63}\.trycloudflare\.com(?=[\s/|]|$)", row)
                if found and found[0].split("/")[2].split(".")[0] not in {"api", "login"}:
                    return found[0], old
            break
    return "", old


def authoritative(host, ns):
    for tcp in (False, True):
        try:
            cmd = ["dig", "@" + ns, host + ".", "A", "+norecurse", "+time=2", "+tries=1",
                   "+noall", "+comments", "+answer"]
            result = subprocess.run(cmd + (["+tcp"] if tcp else []), capture_output=True,
                                    text=True, timeout=5, check=False)
        except FileNotFoundError:
            return "dig-missing"
        except subprocess.TimeoutExpired:
            continue
        flags = re.search(r"flags: ([^;]*);", result.stdout)
        code = re.search(r"status: ([A-Z]+)", result.stdout)
        if not flags or not code:
            continue
        if "aa" not in flags[1].split():
            return "non-authoritative-" + code[1]
        if code[1] == "NOERROR":
            return "AA-A" if re.search(r"\sIN\s+A\s+", result.stdout) else "AA-no-A"
        return "AA-" + code[1]
    return "no-response"


def check(url):
    host = url[8:]
    with ThreadPoolExecutor(max_workers=7) as pool:
        jobs = {n: pool.submit(authoritative, host, n + ".ns.cloudflare.com")
                for n in ("kevin", "marjory")}
        for provider in ("google", "cloudflare", "runner"):
            jobs[provider] = pool.submit(resolve, host, provider)
        jobs["HTTPS"] = pool.submit(edge, url)
        return {k: job.result() for k, job in jobs.items()}


def start(log, out):
    def record(line):
        print(line, flush=True)
        with (out / "dns.txt").open("a") as report:
            print(line, file=report)

    url, legacy = compare(log.read_text(errors="replace"))
    record("Assigned hostname = " + (url[8:] or "missing"))
    record("Previous extraction = " + (legacy[8:] or "missing"))
    if not url:
        raise SystemExit("Startup URL unavailable. Refusing to guess.")
    record("Comparison = " + ("MATCH" if legacy == url else "MISMATCH, using startup URL"))
    for attempt in range(7):
        if attempt:
            time.sleep(12)
        status = check(url)
        record(time.strftime("%H:%M:%S UTC ", time.gmtime()) +
               " ".join(f"{k}={v}" for k, v in status.items()))
        if status["HTTPS"] == "401-gateway":
            info = dict(enabled=True, chat=url, chat_auth="password", chat_requested=True,
                        grafana="", prometheus="", deadline=int(time.time()) + 900)
            (out / "links.json").write_text(json.dumps(info))
            return
        if status["HTTPS"].startswith("2"):
            raise SystemExit("Unexpected anonymous access. Stop the tunnel.")
    raise SystemExit("No verified public password challenge.")


def hold(state, out):
    info = json.loads((out / "links.json").read_text())
    pids = [int(pid) for pid in state.read_text().splitlines()[1:]]
    last = ""
    while time.time() < info["deadline"]:
        for pid in pids:
            os.kill(pid, 0)
        last = edge(info["chat"])
        print("Chat HTTPS=" + last, flush=True)
        if last.startswith("2"):
            raise SystemExit("Unexpected anonymous access.")
        time.sleep(max(0, min(30, info["deadline"] - time.time())))
    if last != "401-gateway":
        raise SystemExit("Final password challenge unavailable.")


if __name__ == "__main__":
    {"start": start, "hold": hold}[sys.argv[1]](Path(sys.argv[2]), Path(sys.argv[3]))
