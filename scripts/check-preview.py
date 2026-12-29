"""Sample temporary preview endpoints without cookies, credentials or redirect following."""
import json
import os
import re
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def check(url, kind):
    data = None
    if kind == "viewer":
        query = dict(refId="A", datasource=dict(type="prometheus", uid="rag-prom"),
                     expr='up{job="rag-api"}', instant=True, range=False,
                     intervalMs=30000, maxDataPoints=300)
        data = json.dumps({"from": "now-15m", "to": "now", "queries": [query]}).encode()
    request = Request(url, data=data, headers={"Content-Type": "application/json"} if data else {})
    try:
        with build_opener(NoRedirect()).open(request, timeout=3) as response:
            mime = response.headers.get_content_type()
            if kind == "edge":
                return f"{response.status} " + ("HTML" if mime == "text/html" else "other")
            body = response.read(4_000_000)
            if kind == "viewer":
                frames = json.loads(body)["results"]["A"]["frames"]
                valid = any(1 in frame["data"]["values"][1] for frame in frames)
            elif kind == "targets":
                targets = json.loads(body)["data"]["activeTargets"]
                valid = any(t["labels"].get("job") == "rag-api" and t["health"] == "up"
                            for t in targets)
            elif kind == "health":
                valid = body.strip() == b"ok"
            elif kind == "script":
                valid = ("javascript" in mime and bool(body))
            else:
                match = re.search(rb'src=["\'](?:\./|/)?(static/js/[\w.-]+\.js)["\']', body)
                if not match:
                    return "no entry JS"
                return check(url + match[1].decode(), "script")
            return "OK" if valid else "bad response"
    except HTTPError as exc:
        exc.close()
        return str(exc.code)
    except OSError as exc:
        return "error-" + type(getattr(exc, "reason", exc)).__name__
    except (ValueError, KeyError, TypeError, IndexError):
        return "error"


def dns_status(host):
    try:
        with build_opener(NoRedirect()).open(
            "https://dns.google/resolve?name=" + host + "&type=A", timeout=4
        ) as response:
            reply = json.load(response)
        if reply["Status"] == 3:
            return "NXDOMAIN"
        if reply["Status"] != 0:
            return "DNS failure"
        return "OK" if any(a["type"] == 1 for a in reply.get("Answer", [])) else "no A"
    except (OSError, ValueError, KeyError, TypeError):
        return "unavailable"


def probe(url):
    if not re.fullmatch(r"https://[a-z0-9-]+\.trycloudflare\.com", url):
        return "invalid", "skipped", False
    dns = dns_status(url.removeprefix("https://"))
    edge = check(url + "/", "edge")
    return dns, edge, dns == "OK" and edge.split()[0] in {
        "200", "301", "302", "303", "307", "308", "401", "403"
    }


def main():
    root = Path(os.environ["RUNNER_TEMP"])
    info = json.loads((root / "reports/links.json").read_text())
    if not info.get("enabled"):
        return
    services = [("grafana", 13000, "/api/ds/query", "viewer"),
                ("prometheus", 19090, "/api/v1/targets", "targets")]
    if info.get("chat_requested", info.get("chat")):
        services.append(("chat", 18501, "/_stcore/health", "health"))
    work = Path((root / "preview.state").read_text().splitlines()[0])
    zone = timezone(timedelta(hours=5, minutes=30))
    rows = []
    while time.time() < info["deadline"]:
        start = time.time()
        stamp = datetime.now(zone).strftime("%H:%M:%S")
        for name, port, path, kind in services:
            if time.time() >= info["deadline"]:
                break
            base = f"http://127.0.0.1:{port}"
            local = check(base + path, kind)
            if name == "chat":
                local += " / JS " + check(base + "/", "entry")
            host = info[name]
            dns, edge, ready = probe(host) if host else ("withheld", "-", True)
            if not ready:
                print(f"::warning::{stamp} IST {name} DNS={dns} HTTPS={edge}", flush=True)
            log = work / f"{port}.log"
            count = "?"
            if log.is_file():
                count = str(log.read_bytes().count(b" ERR "))
            row = f"| {stamp} | {name} | {local} | {dns} | {edge} | {count} |"
            rows.append(row)
            print(row, flush=True)
        time.sleep(max(0, min(start + 60, info["deadline"]) - time.time()))
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as out:
        print("### Preview diagnostics", file=out)
        print("Local checks cover Grafana viewer queries, Prometheus targets and Streamlit "
              "health plus the entry script. Lazy modules and browser sessions are untested. "
              "Edge checks have no login. A redirect, 401, 403 or HTML may be the email gate. "
              "Errors are cumulative cloudflared log counts.\n", file=out)
        print("| IST | Service | Runner | Google DNS | Edge HTTP | ERR lines |", file=out)
        print("|---|---|---|---|---|---|", *rows, sep="\n", file=out)


if __name__ == "__main__":
    if sys.argv[1:] == ["--ready"]:
        result, status, ok = probe(sys.stdin.readline().strip())
        print(f"Google DNS={result} HTTPS={status}")
        sys.exit(0 if ok else 1)
    main()
