import React, { useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import hljs from "highlight.js/lib/common";
import "highlight.js/styles/github-dark.css";
import "@fontsource-variable/inter/index.css";
import "@fontsource-variable/manrope/index.css";
import {
  ImagePlus,
  ArrowUp,
  ArrowRight,
  ChevronDown,
  Check,
  Copy,
  CodeXml,
  Download,
  Ellipsis,
  FileText,
  Lightbulb,
  LogOut,
  Mic,
  Moon,
  PanelLeft,
  Paperclip,
  PenLine,
  Plus,
  RefreshCw,
  Search,
  Square,
  SquarePen,
  Sun,
  Terminal,
  Trash2,
  Volume2,
  X,
  Sparkles,
  Eye,
  EyeOff,
} from "lucide-react";
import { extract } from "./read";
import "./style.css";

const models = ["GPT-OSS 20B", "GPT-OSS 120B"];
const ideas = [
  [
    Terminal,
    "Troubleshoot",
    "Why does my Kubernetes pod keep restarting?",
    "violet",
  ],
  [
    CodeXml,
    "Code",
    "Write a Python script to group log entries by severity.",
    "blue",
  ],
  [PenLine, "Write", "Draft a short project update for my team.", "peach"],
  [
    Lightbulb,
    "Brainstorm",
    "Suggest three AI projects I can build in a weekend.",
    "green",
  ],
];
async function api(path, method = "GET", data) {
  const res = await fetch("/nova/" + path, {
    method,
    headers: { "X-Nova": "1", "Content-Type": "application/json" },
    body: data ? JSON.stringify(data) : undefined,
  });
  if (!res.ok) {
    const detail = (await res.json().catch(() => ({}))).detail;
    throw Error(
      typeof detail === "string" ? detail : "Check your inputs or try again.",
    );
  }
  return path === "respond" ? res : res.json();
}
function Orb({ small = false }) {
  const id = React.useId();
  return (
    <svg
      viewBox="-110 -110 220 220"
      className={small ? "orb small" : "orb"}
      aria-hidden="true"
    >
      <defs>
        <linearGradient id={id} x1="0" x2="1" y1=".2" y2=".8">
          <stop stopColor="#4534ee" />
          <stop offset=".35" stopColor="#9660fe" />
          <stop offset=".64" stopColor="#fc83ad" />
          <stop offset="1" stopColor="#ffa85d" />
        </linearGradient>
      </defs>
      {Array.from({ length: small ? 14 : 56 }, (_, i) => {
        const t = i / (small ? 14 : 56);
        return (
          <ellipse
            key={i}
            cx="0"
            cy={10 * Math.sin(t * 6.28)}
            rx={50 + 19 * Math.sin(t * 6.28)}
            ry={88 - 9 * Math.cos(t * 6.28)}
            transform={"rotate(" + t * 360 + ")"}
            stroke={"url(#" + id + ")"}
            strokeWidth={small ? 6 : 2.1}
            opacity={small ? 0.95 : 0.84}
            fill="none"
          />
        );
      })}
    </svg>
  );
}
function Brand() {
  return (
    <div className="brand flex items-center gap-2">
      <Orb small />
      Nova
    </div>
  );
}
function Button({ icon: Icon, label, click, ...props }) {
  return (
    <button
      type="button"
      title={label}
      aria-label={label}
      className="icon"
      onClick={click}
      {...props}
    >
      <Icon size={17} />
    </button>
  );
}
function Login({ enter, temp }) {
  const [reg, R] = useState(true),
    [err, E] = useState(""),
    [busy, B] = useState(false),
    [visible, V] = useState(false);
  async function submit(e) {
    e.preventDefault();
    B(true);
    E("");
    try {
      const data = Object.fromEntries(new FormData(e.currentTarget));
      enter((await api("login", "POST", { ...data, register: reg })).user);
    } catch (x) {
      E(x.message);
    } finally {
      B(false);
    }
  }
  return (
    <div className="login">
      <section>
        <Brand />
        <div className="splash">
          <Orb />
          <h1>
            Room for
            <br />
            big ideas.
          </h1>
          <p>
            From a stubborn bug to a blank page,
            <br />
            start with a conversation.
          </p>
        </div>
        <span className="label">NOVA / AI WORKSPACE</span>
      </section>
      <main>
        <form onSubmit={submit}>
          <div className="mobile">
            <Brand />
          </div>
          <h2>{reg ? "Create your workspace" : "Welcome back"}</h2>
          <p>
            {temp
              ? "This preview clears accounts and chats when the temporary server is removed."
              : "Your conversations are saved to your account."}
          </p>
          <label>
            Username
            <input
              name="name"
              placeholder="Your username"
              required
              autoComplete="username"
              pattern="[a-zA-Z0-9_.\-]{2,32}"
              title="2–32 letters, numbers, dots, hyphens or underscores"
            />
          </label>
          <label>
            Password
            <div className="relative">
              <input
                name="password"
                type={visible ? "text" : "password"}
                minLength={10}
                maxLength={128}
                required
                autoComplete={reg ? "new-password" : "current-password"}
                placeholder={
                  reg ? "At least 10 characters" : "Enter your password"
                }
              />
              <Button
                icon={visible ? EyeOff : Eye}
                label="Show or hide password"
                click={() => V(!visible)}
              />
            </div>
          </label>
          {reg && (
            <label>
              Chat access key
              <input
                name="invite"
                type="password"
                required
                placeholder="Your workspace invitation key"
                autoComplete="off"
              />
            </label>
          )}
          {err && <p role="alert">{err}</p>}
          <button disabled={busy} className="primary">
            {busy ? "Please wait…" : reg ? "Create account" : "Sign in"}{" "}
            <ArrowRight size={18} />
          </button>
          <button
            type="button"
            className="swap"
            onClick={() => {
              R(!reg);
              E("");
            }}
          >
            {reg
              ? "Already have an account? Sign in"
              : "New here? Create an account"}
          </button>
        </form>
      </main>
    </div>
  );
}
function CopyBtn({ value }) {
  const [ok, S] = useState(false);
  return (
    <Button
      icon={ok ? Check : Copy}
      label={ok ? "Copied" : "Copy"}
      click={async () => {
        try {
          await navigator.clipboard.writeText(value);
          S(true);
          setTimeout(() => S(false), 1500);
        } catch {
          alert("Select the text and copy it manually.");
        }
      }}
    />
  );
}
function Pre({ children }) {
  const code = String(children.props.children),
    lang = children.props.className?.replace("language-", "") || "text";
  return (
    <div className="code">
      <div className="flex justify-between items-center px-3">
        {lang}
        <CopyBtn value={code} />
      </div>
      <pre>
        <code
          dangerouslySetInnerHTML={{
            __html: hljs.highlight(code, {
              language: hljs.getLanguage(lang) ? lang : "plaintext",
            }).value,
          }}
        />
      </pre>
    </div>
  );
}
const elements = {
  pre: Pre,
  img: ({ alt }) => <span>{alt}</span>,
  a: ({ href, children }) => (
    <a href={href} target="_blank" rel="noopener noreferrer">
      {children}
    </a>
  ),
};
const Reply = React.memo(function Reply({ text }) {
  return (
    <div className="md">
      <Markdown remarkPlugins={[remarkGfm]} skipHtml components={elements}>
        {text}
      </Markdown>
    </div>
  );
});
function Voice({ text }) {
  const [on, S] = useState(false);
  useEffect(() => () => window.speechSynthesis?.cancel(), []);
  if (!window.speechSynthesis) return null;
  return (
    <Button
      icon={on ? Square : Volume2}
      label={on ? "Stop reading" : "Read aloud"}
      click={() => {
        speechSynthesis.cancel();
        if (on) {
          S(false);
          return;
        }
        const a = new SpeechSynthesisUtterance(text);
        a.onend = a.onerror = () => S(false);
        S(true);
        speechSynthesis.speak(a);
      }}
    />
  );
}
function Workspace({ user, temp, leave }) {
  const [items, L] = useState([]),
    [current, C] = useState(null),
    [draft, D] = useState(""),
    [pending, P] = useState(null),
    [err, E] = useState(""),
    [side, S] = useState(innerWidth > 800),
    [filter, F] = useState(""),
    [model, M] = useState(0),
    [pop, O] = useState(""),
    [file, A] = useState(null),
    [art, setArt] = useState(false),
    [size, setSize] = useState("1024x1024"),
    [reading, R] = useState(false),
    [mic, H] = useState(false),
    [dark, T] = useState(localStorage.novaTheme === "dark");
  const input = useRef(),
    picker = useRef(),
    scroll = useRef(),
    cancel = useRef(),
    rec = useRef(),
    stick = useRef(true),
    seq = useRef(0);
  const load = () =>
    api("chats")
      .then(L)
      .catch((x) => E(x.message));
  useEffect(() => {
    load();
    const close = (e) => {
      if (!e.target.closest(".popwrap")) O("");
    };
    document.addEventListener("click", close);
    return () => {
      document.removeEventListener("click", close);
      cancel.current?.abort();
      rec.current?.stop();
    };
  }, []);
  useEffect(() => {
    localStorage.novaTheme = dark ? "dark" : "light";
  }, [dark]);
  useEffect(() => {
    if (stick.current && scroll.current)
      scroll.current.scrollTop = scroll.current.scrollHeight;
  }, [current, pending]);
  useEffect(() => {
    input.current.style.height = "auto";
    input.current.style.height =
      Math.min(175, input.current.scrollHeight) + "px";
  }, [draft]);
  function fill(s) {
    D(s);
    input.current.focus();
  }
  async function open(id) {
    if (pending) return;
    const n = ++seq.current;
    try {
      const value = id ? await api("chats/" + id) : null;
      if (n !== seq.current) return;
      C(value);
      setArt(false);
      stick.current = true;
      A(null);
      fill("");
      E("");
      O("");
      F("");
      if (innerWidth <= 800) S(false);
    } catch (x) {
      E(x.message);
    }
  }
  async function manage(item, del) {
    O("");
    try {
      if (del) {
        if (!confirm("Delete this conversation permanently?")) return;
        await api("chats/" + item.id, "DELETE");
        if (current?.id === item.id) open();
      } else {
        let title = prompt("Conversation title", item.title)?.trim();
        if (!title) return;
        const chat = await api("chats/" + item.id, "PATCH", { title });
        if (current?.id === item.id) C(chat);
      }
      load();
    } catch (x) {
      E(x.message);
    }
  }
  function download() {
    const blob = new Blob(
      [
        current.turns
          .map((t) => "You\n" + t.question + "\n\nNova\n" + t.answer)
          .join("\n\n"),
      ],
      { type: "text/plain" },
    );
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = "nova-chat.txt";
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  }
  async function selectFile(f) {
    if (!f || reading || pending) return;
    if (art) {
      E("Switch off Create image to attach a file for analysis.");
      return;
    }
    const session = seq.current;
    E("");
    R(true);
    try {
      const result = await extract(f);
      if (session === seq.current) A(result);
    } catch (x) {
      if (session === seq.current) {
        E(x.message);
        A(null);
      }
    } finally {
      R(false);
    }
  }
  async function draw(q) {
    seq.current++;
    rec.current?.stop();
    E("");
    O("");
    D("");
    stick.current = true;
    P({ question: q, answer: "", drawing: true });
    try {
      const saved = await api("images", "POST", {
        prompt: q,
        chat: current?.id || "",
        size,
      });
      C(saved);
      setArt(false);
      load();
    } catch (error) {
      D(q);
      E(error.message);
    } finally {
      P(null);
    }
  }
  async function send(retry = false) {
    const last = current?.turns.at(-1),
      q = retry
        ? last.question
        : draft.trim() ||
          (file?.image
            ? "Describe this image and explain the important details."
            : "");
    if (!q || pending || reading) return;
    if (art && !retry) return draw(q);
    seq.current++;
    rec.current?.stop();
    stick.current = true;
    E("");
    O("");
    cancel.current = new AbortController();
    const attach = retry ? null : file;
    const next = {
      question: q,
      answer: "",
      vision: !!attach?.image,
      file: attach?.name || "",
      engine: model ? "large" : "default",
    };
    P({ ...next, retry });
    if (!retry) {
      D("");
      A(null);
    }
    try {
      const res = await fetch("/nova/respond", {
        method: "POST",
        headers: { "X-Nova": "1", "Content-Type": "application/json" },
        body: JSON.stringify({
          chat: current?.id || "",
          ...next,
          image: attach?.image || "",
          attachment: attach?.text || "",
          retry,
        }),
        signal: cancel.current.signal,
      });
      if (!res.ok) {
        const e = await res.json().catch(() => ({}));
        throw Error(
          typeof e.detail === "string"
            ? e.detail
            : "Request failed. Check the connection.",
        );
      }
      const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
      let buf = "";
      while (true) {
        const { value, done } = await reader.read();
        if (done) throw Error("Response interrupted. Try again.");
        buf += value;
        const lines = buf.split("\n");
        buf = lines.pop();
        for (const line of lines) {
          if (!line) continue;
          const data = JSON.parse(line);
          if (data.error) throw Error(data.error);
          if (data.done) {
            const turns = current?.turns || [];
            C({
              id: data.id,
              title: data.title,
              turns: [...(retry ? turns.slice(0, -1) : turns), next],
            });
            load();
            return;
          }
          next.answer += data.text;
          P({ ...next, retry });
        }
      }
    } catch (x) {
      E(x.name === "AbortError" ? "Generation stopped." : x.message);
      if (!retry) {
        D(q);
        A(attach);
      }
    } finally {
      P(null);
    }
  }
  function dictate() {
    if (mic) {
      rec.current?.stop();
      return;
    }
    const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!Speech) {
      E("Voice input is unavailable in this browser.");
      return;
    }
    const r = new Speech();
    rec.current = r;
    r.lang = navigator.language;
    r.onresult = (e) =>
      fill((draft + " " + e.results[0][0].transcript).trim().slice(0, 2000));
    r.onend = () => H(false);
    r.onerror = () =>
      E("Voice input unavailable. Check microphone permission.");
    r.start();
    H(true);
  }
  const turns = current?.turns || [],
    empty = !pending && !turns.length;
  const list = items.filter((i) =>
    i.title.toLowerCase().includes(filter.toLowerCase()),
  );
  return (
    <div className={"app " + (side ? "shown " : "") + (dark ? "dark" : "")}>
      {side && <div className="scrim" onClick={() => S(false)} />}
      <aside>
        <div className="flex items-center justify-between">
          <Brand />
          <Button
            label="Close sidebar"
            icon={PanelLeft}
            click={() => S(false)}
          />
        </div>
        <button className="new" disabled={!!pending} onClick={() => open()}>
          <SquarePen size={17} />
          New chat
          <Plus className="ml-auto" size={17} />
        </button>
        <div className="search">
          <Search size={16} />
          <input
            placeholder="Search chats"
            aria-label="Search chats"
            value={filter}
            onChange={(e) => F(e.target.value)}
          />
        </div>
        <div className="label">Recent chats</div>
        <div className="history">
          {!list.length && (
            <p>
              {filter
                ? "No matching titles"
                : "Your conversations will appear here."}
            </p>
          )}
          {list.map((i) => (
            <div
              className={
                "row popwrap " + (i.id === current?.id ? "active" : "")
              }
              key={i.id}
            >
              <button
                className="truncate flex-1 text-left"
                disabled={!!pending}
                onClick={() => open(i.id)}
              >
                {i.title}
              </button>
              <Button
                icon={Ellipsis}
                disabled={!!pending}
                label="Chat options"
                click={() => O(pop === i.id ? "" : i.id)}
              />
              {pop === i.id && (
                <div className="menu">
                  <button onClick={() => manage(i, false)}>
                    <PenLine />
                    Rename
                  </button>
                  <button onClick={() => manage(i, true)}>
                    <Trash2 />
                    Delete
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
        {temp && (
          <div className="note">
            <span />
            Temporary preview
            <p>Chat history clears when this workspace is removed.</p>
          </div>
        )}
        <div className="account">
          <b>{user[0].toUpperCase()}</b>
          <div className="truncate flex-1">{user}</div>
          <Button
            icon={LogOut}
            label="Sign out"
            disabled={!!pending}
            click={() =>
              api("logout", "POST")
                .then(leave)
                .catch((x) => E(x.message))
            }
          />
        </div>
      </aside>
      <main>
        <header>
          {!side && (
            <Button
              label="Open sidebar"
              icon={PanelLeft}
              click={() => S(true)}
            />
          )}
          <div className="popwrap">
            <button
              className="model"
              onClick={() => O(pop === "model" ? "" : "model")}
              disabled={!!pending || !!file?.image || art}
            >
              <Sparkles size={16} />
              {art
                ? "GPT Image 2"
                : file?.image || pending?.vision
                  ? "Qwen Vision"
                  : models[model]}
              <ChevronDown size={15} />
            </button>
            {pop === "model" && (
              <div className="menu">
                {models.map((m, i) => (
                  <button
                    key={m}
                    onClick={() => {
                      M(i);
                      O("");
                    }}
                  >
                    {m}
                    {model === i && <Check />}
                  </button>
                ))}
              </div>
            )}
          </div>
          <span className="truncate flex-1 text-center title">
            {current?.title}
          </span>
          {current && (
            <Button label="Download chat" icon={Download} click={download} />
          )}
          <Button
            label="Toggle theme"
            icon={dark ? Sun : Moon}
            click={() => T(!dark)}
          />
        </header>
        <div className={"body " + (empty ? "welcome" : "")}>
          {empty ? (
            <div className="hello">
              <Orb />
              <h1>What’s on your mind?</h1>
              <p>Ask a question, explore an idea, or work through a problem.</p>
            </div>
          ) : (
            <div
              className="thread"
              ref={scroll}
              onScroll={(e) => {
                const el = e.currentTarget;
                stick.current =
                  el.scrollHeight - el.scrollTop - el.clientHeight < 95;
              }}
            >
              <div className="wrap">
                {[
                  ...(pending?.retry ? turns.slice(0, -1) : turns),
                  ...(pending ? [pending] : []),
                ].map((t, i) => (
                  <article key={i}>
                    <div className="question">
                      {t.file && (
                        <small>
                          <FileText size={14} />
                          {t.file}
                        </small>
                      )}
                      {t.question}
                    </div>
                    <div className="answer">
                      <Orb small />
                      <div className="min-w-0 flex-1">
                        <strong>Nova</strong>
                        <small>
                          {t.picture || t.drawing
                            ? "GPT Image 2"
                            : t.vision
                              ? "Qwen 3.8 27B · Vision"
                              : models[Number(t.engine === "large")]}
                        </small>
                        {t.drawing ? (
                          <div role="status" className="thinking">
                            Creating your image… Keep this tab open.
                          </div>
                        ) : t.picture ? (
                          <figure className="artwork">
                            <img
                              src={"/nova/images/" + t.picture}
                              alt={t.question}
                              onLoad={() => {
                                if (stick.current && scroll.current)
                                  scroll.current.scrollTop =
                                    scroll.current.scrollHeight;
                              }}
                            />
                            <figcaption>
                              {t.size.replace("x", " × ")}
                              <a
                                href={"/nova/images/" + t.picture}
                                download={"nova-" + t.picture + ".png"}
                              >
                                <Download size={15} />
                                Download PNG
                              </a>
                              <button
                                disabled={!!pending || reading || !!file}
                                onClick={() => {
                                  setArt(true);
                                  setSize(t.size);
                                  fill(t.question);
                                }}
                              >
                                Reuse prompt
                              </button>
                            </figcaption>
                          </figure>
                        ) : t.answer ? (
                          <Reply text={t.answer} />
                        ) : (
                          <div className="thinking">Thinking…</div>
                        )}
                        {t !== pending && !t.picture && (
                          <div className="tools">
                            <CopyBtn value={t.answer} />
                            <Voice text={t.answer} />
                            {i === turns.length - 1 &&
                              !art &&
                              !t.file &&
                              !pending && (
                                <Button
                                  icon={RefreshCw}
                                  label="Regenerate"
                                  click={() => send(true)}
                                />
                              )}
                          </div>
                        )}
                      </div>
                    </div>
                  </article>
                ))}
              </div>
            </div>
          )}
          <div className="wrap controls">
            {err && (
              <div role="alert">
                {err}
                <Button icon={X} label="Dismiss" click={() => E("")} />
              </div>
            )}
            <div className="composer">
              {art && (
                <div className="artOptions">
                  <strong>Image size</strong>
                  <select
                    aria-label="Image size"
                    value={size}
                    disabled={!!pending}
                    onChange={(e) => setSize(e.target.value)}
                  >
                    <option value="1024x1024">Square · 1:1</option>
                    <option value="1536x1024">Landscape · 3:2</option>
                    <option value="1024x1536">Portrait · 2:3</option>
                  </select>
                </div>
              )}
              {(file || reading) && (
                <div className="file">
                  {file?.image && !reading ? (
                    <img
                      src={file.image}
                      alt="Image preview"
                      className="thumb"
                    />
                  ) : (
                    <FileText size={16} />
                  )}
                  <span className="truncate">
                    {reading ? "Reading…" : file.name}
                  </span>
                  {!reading && (
                    <Button
                      label="Remove file"
                      icon={X}
                      click={() => A(null)}
                    />
                  )}
                </div>
              )}
              <textarea
                aria-label="Message Nova"
                ref={input}
                rows={1}
                placeholder={
                  art
                    ? "Describe the image, style, lighting and composition…"
                    : file?.image
                      ? "Ask about this image…"
                      : "Ask Nova anything…"
                }
                onPaste={(e) => {
                  const image = Array.from(e.clipboardData.files).find((f) =>
                    f.type.startsWith("image/"),
                  );
                  if (image) {
                    e.preventDefault();
                    selectFile(image);
                  }
                }}
                maxLength={2000}
                value={draft}
                disabled={!!pending}
                onChange={(e) => D(e.target.value)}
                onKeyDown={(e) => {
                  if (
                    e.key === "Enter" &&
                    !e.shiftKey &&
                    !e.nativeEvent.isComposing
                  ) {
                    e.preventDefault();
                    send();
                  }
                }}
              />
              <div className="bar">
                <input
                  type="file"
                  hidden
                  ref={picker}
                  accept="image/jpeg,image/png,image/webp,.pdf,.docx,.txt,.md,.log,.csv,.json,.py"
                  onChange={async (e) => {
                    const f = e.target.files[0];
                    e.target.value = "";
                    selectFile(f);
                  }}
                />
                <button
                  className="attach"
                  title="Attach an image or document, or paste a screenshot into the message"
                  disabled={!!pending || reading || art}
                  onClick={() => picker.current.click()}
                >
                  <Paperclip size={17} />
                  Attach
                </button>
                <button
                  className="attach artToggle"
                  aria-pressed={art}
                  aria-label="Create image"
                  disabled={!!pending || reading || !!file}
                  onClick={() => {
                    setArt(!art);
                    E("");
                    O("");
                    input.current.focus();
                  }}
                >
                  <ImagePlus size={17} /> <span>Create image</span>
                </button>
                <div className="flex-1" />
                <Button
                  label={mic ? "Stop dictation" : "Voice input"}
                  icon={mic ? Square : Mic}
                  click={dictate}
                  disabled={!!pending}
                />
                <button
                  className="send"
                  disabled={
                    pending?.drawing ||
                    (!pending && ((!draft.trim() && !file?.image) || reading))
                  }
                  aria-label={
                    pending?.drawing
                      ? "Creating image"
                      : pending
                        ? "Stop"
                        : art
                          ? "Generate image"
                          : "Send"
                  }
                  onClick={() => (pending ? cancel.current.abort() : send())}
                >
                  {pending?.drawing ? (
                    <Sparkles size={16} />
                  ) : pending ? (
                    <Square fill="currentColor" size={15} />
                  ) : (
                    <ArrowUp size={21} />
                  )}
                </button>
              </div>
            </div>
            {empty && !art && (
              <div className="ideas">
                {ideas.map(([I, t, q, c]) => (
                  <button key={t} className={c} onClick={() => fill(q)}>
                    <I size={16} />
                    {t}
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>
        <footer>
          {art
            ? "Sends only this prompt to OpenAI. API charges apply. Five attempts per workspace daily."
            : file?.image
              ? "The image goes to Groq when you send. Hide any secrets first."
              : file
                ? "Extracted text goes to Groq for this question only."
                : "Nova can make mistakes. Check important details. Keep sensitive data out of chat."}
        </footer>
      </main>
    </div>
  );
}
function App() {
  const [me, set] = useState(null);
  useEffect(() => {
    api("me")
      .then(set)
      .catch(() => set({ failed: true }));
  }, []);
  if (!me)
    return (
      <div className="loading">
        <Orb />
      </div>
    );
  if (me.failed)
    return (
      <button className="loading" onClick={() => location.reload()}>
        Connection unavailable. Retry
      </button>
    );
  return me.user ? (
    <Workspace
      user={me.user}
      temp={me.temporary}
      leave={() => set({ ...me, user: null })}
    />
  ) : (
    <Login temp={me.temporary} enter={(user) => set({ ...me, user })} />
  );
}
createRoot(document.getElementById("root")).render(<App />);
