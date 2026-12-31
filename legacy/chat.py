"""Local Streamlit client for the DevOps Docs Assistant API."""

import hmac
import html
import math
import os
import re
from pathlib import Path

import httpx
from dotenv import dotenv_values

ROOT = Path(__file__).resolve().parents[1]
ENDPOINT = os.getenv("RAG_API_ENDPOINT", "http://127.0.0.1:8000/ask")
ERRORS = {
    401: "The API rejected the local key. Check APP_API_KEY in the project .env and restart the API.",
    422: "Shorten your question and try again.",
    429: "The API request limit was reached. Wait one minute before trying again.",
    502: "The answer provider could not complete this request.",
    503: "Retrieval or the answer provider is temporarily unavailable.",
    504: "The answer provider timed out. Try again shortly.",
}


class ChatError(Exception):
    """A message suitable for display without upstream request details."""


def validate_reply(data):
    if not isinstance(data, dict):
        raise ValueError
    status = data.get("status")
    answer = data.get("answer")
    citations = data.get("citations")
    if (status not in ("answered", "insufficient_context") or not isinstance(answer, str)
            or not answer.strip() or not isinstance(citations, list)
            or bool(citations) != (status == "answered")):
        raise ValueError
    for item in citations:
        if (not isinstance(item, dict)
                or not all(isinstance(item.get(k), str) and item[k].strip()
                           for k in ("source", "quote", "chunk_id"))
                or type(item.get("score")) not in (int, float) or not math.isfinite(item["score"])):
            raise ValueError
    return {"answer": answer, "citations": citations, "status": status}


def ask(question, key, client):
    try:
        response = client.post(ENDPOINT, headers={"X-API-Key": key}, json={"question": question})
    except httpx.TimeoutException:
        raise ChatError("The API timed out. Try again shortly.") from None
    except httpx.RequestError:
        raise ChatError("Cannot reach the API on port 8000. Check that Uvicorn is running.") from None
    if response.status_code != 200:
        raise ChatError(ERRORS.get(response.status_code, "The API returned an unexpected response."))
    try:
        return validate_reply(response.json())
    except (ValueError, OverflowError):
        raise ChatError("The API returned an unreadable answer.") from None


STYLES = """
<style>
[data-testid="stMainBlockContainer"] {max-width: 62rem; padding-top: 2.4rem;}
.docs-cover {position:relative; isolation:isolate; overflow:hidden; border-radius:22px;
 background:linear-gradient(115deg,#102e30 8%,#175657 70%,#246c66); color:#fff;
 padding:clamp(1.5rem,4vw,3.5rem); margin-bottom:.65rem;}
.docs-cover h1 {position:relative; z-index:1; color:#fff; font-family:Georgia,serif;
 font-weight:500; letter-spacing:-.045em; font-size:clamp(2.3rem,6vw,4.1rem);
 max-width:77%; line-height:1.06; margin:0; padding:0;}
.docs-cover p {position:relative;z-index:1;color:#d7ece4;max-width:75%;margin:.9rem 0 0;}
.docs-orbit {position:absolute;z-index:0;right:-7rem;top:-7rem;width:25rem;height:25rem;
 border-radius:50%;background:repeating-radial-gradient(ellipse at 45% 52%,transparent 0 12px,
 rgba(193,239,196,.25) 13px 14px,transparent 15px 23px);transform:skew(-18deg);}
.docs-text {white-space:pre-wrap;overflow-wrap:anywhere;font-size:1rem;line-height:1.65;}
.docs-text code {white-space:pre-wrap;}
.docs-quote {border-inline-start:3px solid #49a59a;padding-inline-start:.85rem;margin:.65rem 0;}
.docs-meta {font-family:monospace;font-size:.84rem;overflow-wrap:anywhere;}
[data-testid="stMain"] .stButton button {min-height:3.75rem; border-radius:14px;
 justify-content:flex-start;text-align:left;padding:.7rem 1rem;}
[data-testid="stMain"] .stButton button:hover {border-color:#319789;}
[data-testid="stChatMessage"] {border-radius:16px;}
@media(max-width:600px){.docs-orbit{opacity:.5;right:-14rem}.docs-cover h1,.docs-cover p{max-width:100%}}
</style>
"""

STARTERS = [
    ("Kubernetes", "How do I troubleshoot Kubernetes CrashLoopBackOff?", "hub"),
    ("Docker", "How do I inspect the logs of a running Docker container?", "deployed_code"),
    ("Linux", "How do I check disk usage and available filesystem space on Linux?", "terminal"),
    ("GitHub Actions", "How can GitHub Actions authenticate to AWS without permanent credentials?", "key"),
]


def display_text(st, text, quote=False):
    # Escape document and user text before applying the limited inline-code formatting.
    escaped = html.escape(text)
    formatted = re.sub(r"(?<!`)`([^`\n]+)`(?!`)", r"<code>\1</code>", escaped)
    cls = "docs-text docs-quote" if quote else "docs-text"
    st.markdown(f'<div class="{cls}">{formatted}</div>', unsafe_allow_html=True)


def render(st, turn, show_details=False):
    with st.chat_message("user"):
        display_text(st, turn["question"])
    with st.chat_message("assistant"):
        if "error" in turn:
            st.error(turn["error"])
            return
        reply = turn["reply"]
        display_text(st, reply["answer"])
        if reply["citations"]:
            count = len(reply["citations"])
            label = "source" if count == 1 else "sources"
            with st.expander(f"View {count} {label}", expanded=show_details):
                for i, citation in enumerate(reply["citations"], 1):
                    if i > 1:
                        st.divider()
                    source = html.escape(citation["source"])
                    st.markdown(f'<strong>[{i}] {source}</strong>', unsafe_allow_html=True)
                    display_text(st, citation["quote"], quote=True)
                    chunk = html.escape(citation["chunk_id"])
                    st.markdown(f'<div class="docs-meta">Similarity {citation["score"]:.3f}'
                                f' · Chunk {chunk}</div>', unsafe_allow_html=True)


def transcript(history):
    lines = []
    for turn in history:
        lines.extend(["You", turn["question"], "", "Docs Assistant"])
        if "error" in turn:
            lines.append(turn["error"])
        else:
            reply = turn["reply"]
            lines.append(reply["answer"])
            for i, item in enumerate(reply["citations"], 1):
                lines.extend([f"[{i}] {item['source']} | {item['chunk_id']} | {item['score']:.3f}",
                              item["quote"]])
        lines.append("")
    return "\n".join(lines)


def main():
    import streamlit as st

    st.set_page_config(page_title="DevOps Docs Assistant", page_icon="📚", layout="wide")
    st.markdown(STYLES, unsafe_allow_html=True)
    access = os.getenv("CHAT_ACCESS_KEY")
    if access and st.session_state.get("authorized") is not True:
        with st.form("access"):
            supplied = st.text_input("Chat access key", type="password")
            if st.form_submit_button("Open chat"):
                if hmac.compare_digest(access.encode(), supplied.encode()):
                    st.session_state["authorized"] = True
                    st.rerun()
                else:
                    st.error("Invalid chat access key.")
        return
    history = st.session_state.setdefault("turns", [])
    with st.sidebar:
        st.header("Chat settings")
        details = st.toggle("Expand sources", value=False)
        if st.button("New chat", icon=":material/add:", disabled=not history):
            history.clear()
            st.rerun()
        st.download_button("Download conversation", transcript(history), file_name="conversation.txt",
                           mime="text/plain", disabled=not history, icon=":material/download:")
    st.markdown('<header class="docs-cover"><div class="docs-orbit" aria-hidden="true"></div>'
                '<h1>DevOps Docs Assistant</h1>'
                '<p>Ask a runbook question and inspect the passages behind the answer.</p>'
                '</header>', unsafe_allow_html=True)
    key = os.getenv("APP_API_KEY") or dotenv_values(ROOT / ".env").get("APP_API_KEY")
    for turn in history:
        render(st, turn, details)
    if not key:
        st.error("Set APP_API_KEY in the project .env to connect to the API.")
        return
    selected = None
    if not history:
        st.subheader("Start with a question")
        for offset in (0, 2):
            for col, (topic, prompt, icon) in zip(st.columns(2), STARTERS[offset:offset + 2]):
                with col:
                    if st.button(prompt, key=topic, icon=f":material/{icon}:",
                                 use_container_width=True):
                        selected = prompt
    typed = st.chat_input("Ask about your DevOps documentation", max_chars=2000)
    question = selected or typed
    if not question or not question.strip():
        return
    turn = {"question": question.strip()}
    with st.chat_message("user"):
        display_text(st, turn["question"])
    with st.spinner("Searching your documentation…"):
        try:
            with httpx.Client(timeout=60, trust_env=False) as client:
                turn["reply"] = ask(turn["question"], key.strip(), client)
        except ChatError as exc:
            turn["error"] = str(exc)
    history.append(turn)
    st.rerun()


if __name__ == "__main__":
    main()
