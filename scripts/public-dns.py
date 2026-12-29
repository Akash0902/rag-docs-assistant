"""Compare the runner resolver with two public resolvers during a temporary preview."""
import json
import os
import re
import socket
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


def main():
    info = json.loads((Path(os.environ["RUNNER_TEMP"]) / "reports/links.json").read_text())
    services = {k: info[k] for k in ("chat", "grafana", "prometheus") if info.get(k)}
    for url in services.values():
        if not re.fullmatch(r"https://[a-z0-9-]+\.trycloudflare\.com", url):
            raise ValueError("Unexpected tunnel URL")
    need_auth = info.get("chat_auth") == "password" and "chat" in services
    verified = False
    providers = ("runner", "google", "cloudflare")
    with ThreadPoolExecutor(max_workers=16) as pool:
        while time.time() < info["deadline"]:
            hosts = ["github.com", *(url[8:] for url in services.values())]
            tasks = [[pool.submit(resolve, h, p) for p in providers] for h in hosts]
            probes = [pool.submit(edge, url) for url in services.values()]
            for i, name in enumerate(["control", *services]):
                status = " ".join(f"{p}={f.result()}" for p, f in zip(providers, tasks[i]))
                http = probes[i-1].result() if i else "-"
                print(f"{name} {hosts[i]} {status} HTTPS={http}", flush=True)
                if name == "chat" and need_auth:
                    if http == "401-gateway":
                        verified = True
                    elif http.startswith("2"):
                        raise SystemExit("::error::Unexpected anonymous success at protected chat. Stopping.")
            time.sleep(max(0, min(45, info["deadline"] - time.time())))
    if need_auth and not verified:
        raise SystemExit("::error::Public chat password challenge could not be verified during preview.")


if __name__ == "__main__":
    main()
