"""Sample temporary preview endpoints without cookies, credentials or redirect following."""
import json
import os
import re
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
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        return "error"


def main():
    root = Path(os.environ["RUNNER_TEMP"])
    info = json.loads((root / "reports/links.json").read_text())
    if not info.get("enabled"):
        return
    services = [("grafana", 13000, "/api/ds/query", "viewer"),
                ("prometheus", 19090, "/api/v1/targets", "targets")]
    if info.get("chat"):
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
            edge = "invalid URL"
            if re.fullmatch(r"https://[a-z0-9-]+\.trycloudflare\.com", host):
                edge = check(host + "/", "edge")
            log = work / f"{port}.log"
            count = "?"
            if log.is_file():
                count = str(log.read_bytes().count(b" ERR "))
            row = f"| {stamp} | {name} | {local} | {edge} | {count} |"
            rows.append(row)
            print(row, flush=True)
        time.sleep(max(0, min(start + 60, info["deadline"]) - time.time()))
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as out:
        print("### Preview diagnostics", file=out)
        print("Local checks cover Grafana viewer queries, Prometheus targets and Streamlit "
              "health plus the entry script. Lazy modules and browser sessions are untested. "
              "Edge checks have no login. A redirect, 401, 403 or HTML may be the email gate. "
              "Errors are cumulative cloudflared log counts.\n", file=out)
        print("| IST | Service | Runner | Edge HTTP | ERR lines |", file=out)
        print("|---|---|---|---|---|", *rows, sep="\n", file=out)


if __name__ == "__main__":
    main()
