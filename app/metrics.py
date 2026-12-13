"""Bounded Prometheus exposition for a single Uvicorn worker."""
import math
import os
from collections import Counter
from threading import Lock


class Metrics:
    def __init__(self):
        self.lock = Lock()
        self.values = Counter()
        self.limits = ("0.1", "0.5", "1", "2", "5", "10", "30", "60", "+Inf")
        for label in self.limits:
            self.values[f'rag_request_seconds_bucket{{le="{label}"}}'] = 0
        self.values["rag_request_seconds_count"] = 0
        self.values["rag_request_seconds_sum"] = 0
        self.rates = {}
        for kind in ("prompt", "completion"):
            raw = os.getenv(f"GROQ_{kind.upper()}_USD_PER_MILLION")
            if raw:
                rate = float(raw)
                if not math.isfinite(rate) or rate < 0:
                    raise ValueError("Invalid token price")
                self.rates[kind] = rate

    def observe(self, status, elapsed):
        with self.lock:
            self.values[f'rag_requests_total{{status="{status}"}}'] += 1
            self.values["rag_request_seconds_sum"] += elapsed
            self.values["rag_request_seconds_count"] += 1
            for label in self.limits:
                if elapsed <= float(label):
                    self.values[f'rag_request_seconds_bucket{{le="{label}"}}'] += 1

    def usage(self, usage):
        with self.lock:
            for kind in ("prompt", "completion"):
                count = usage.get(kind + "_tokens")
                if type(count) is int and count >= 0:
                    self.values[f'rag_tokens_total{{kind="{kind}"}}'] += count
                    if len(self.rates) == 2:
                        self.values["rag_estimated_cost_usd_total"] += count * self.rates[kind] / 1e6

    def export(self):
        with self.lock:
            return "# TYPE rag_request_seconds histogram\n" + "".join(
                f"{name} {value}\n" for name, value in self.values.items()
            )
