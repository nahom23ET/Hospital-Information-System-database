"use client";
import Link from "next/link";
import { useRef, useState } from "react";
import { Sparkles, X } from "lucide-react";
import type { AssistantLabels } from "@/lib/assistant-labels";

type Msg = { from: "me" | "it"; text: string; links?: { href: string; label: string }[] };

export function Assistant({ labels: l }: { labels: AssistantLabels }) {
  const ref = useRef<HTMLDialogElement>(null);
  const end = useRef<HTMLDivElement>(null);
  const [msgs, setMsgs] = useState<Msg[]>([]);
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);

  async function ask(question: string) {
    if (!question.trim() || busy) return;
    const history = msgs.slice(-6).map(({ from, text }) => ({ from, text }));
    setMsgs((m) => [...m, { from: "me", text: question }]);
    setText("");
    setBusy(true);
    let reply: Msg;
    try {
      const r = await fetch("/api/assistant", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ question, history }) });
      if (!r.ok) throw new Error();
      reply = { from: "it", ...(await r.json()) };
    } catch {
      reply = { from: "it", text: l.failed };
    }
    setMsgs((m) => [...m, reply]);
    setBusy(false);
    requestAnimationFrame(() => end.current?.scrollIntoView({ block: "nearest" }));
  }

  return (
    <>
      <button type="button" className="btn btn-primary no-print fixed bottom-4 right-4 z-40 shadow-lg" onClick={() => { ref.current?.showModal(); document.getElementById("assistant-q")?.focus(); }} aria-haspopup="dialog"><Sparkles size={18} aria-hidden /><span className="max-sm:sr-only">{l.open}</span></button>
      <dialog ref={ref} aria-labelledby="assistant-title">
        <div className="flex h-[min(38rem,86dvh)] flex-col">
          <div className="flex items-center justify-between border-b border-line px-5 py-3">
            <h2 id="assistant-title" className="text-xl font-bold">{l.title}</h2>
            <button type="button" className="btn btn-plain btn-sm" onClick={() => ref.current?.close()}><X size={18} aria-hidden /><span className="sr-only">{l.close}</span></button>
          </div>
          <div className="flex-1 overflow-y-auto px-5 py-4" tabIndex={0} role="log" aria-label={l.title}>
            <p className="mb-4 text-muted">{l.hello}</p>
            {!msgs.length && <div className="flex flex-wrap gap-2">{l.examples.map((e) => <button key={e} type="button" className="btn btn-plain btn-sm text-left" onClick={() => ask(e)}>{e}</button>)}</div>}
            <ol className="grid gap-3">
              {msgs.map((m, i) => (
                <li key={i} className={`max-w-[88%] rounded-xl px-4 py-2.5 ${m.from === "me" ? "justify-self-end bg-primary-soft" : "justify-self-start bg-info-soft"}`}>
                  <p className="whitespace-pre-line break-words">{m.text}</p>
                  {m.links?.map((k) => <Link key={k.href} href={k.href} className="link mr-4 inline-block py-1" onClick={() => ref.current?.close()}>{k.label}</Link>)}
                </li>
              ))}
            </ol>
            {busy && <p className="mt-3 text-muted">{l.thinking}</p>}
            <div ref={end} />
          </div>
          <form className="flex gap-2 border-t border-line p-4" onSubmit={(e) => { e.preventDefault(); void ask(text); }}>
            <label className="sr-only" htmlFor="assistant-q">{l.placeholder}</label>
            <input id="assistant-q" className="input" value={text} onChange={(e) => setText(e.target.value)} placeholder={l.placeholder} maxLength={500} autoComplete="off" />
            <button className="btn btn-primary" disabled={busy}>{l.send}</button>
          </form>
        </div>
      </dialog>
    </>
  );
}
