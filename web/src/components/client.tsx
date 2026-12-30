"use client";
import { createContext, startTransition, useActionState, useContext, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { X } from "lucide-react";
import type { Result } from "@/lib/action";

type Action = (prev: Result, fd: FormData) => Promise<Result>;

let say: ((m: string) => void) | null = null;
/** One polite status area, so screen readers hear every result. */
export function Announcer() {
  const [msg, setMsg] = useState("");
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>;
    say = (m) => { setMsg(m); clearTimeout(timer); timer = setTimeout(() => setMsg(""), 7000); };
    return () => { say = null; clearTimeout(timer); };
  }, []);
  return (
    <div role="status" aria-live="polite" className="no-print pointer-events-none fixed inset-x-3 bottom-4 z-50 flex justify-center">
      {msg && <p className="rounded-lg bg-ink px-5 py-3 font-semibold text-surface shadow-lg">{msg}</p>}
    </div>
  );
}

/** Whose record this page shows. Every form in the portal sends it along, so nothing is saved to the wrong person. */
const RecordContext = createContext<number | null>(null);
export function ShownRecord({ id, children }: { id: number; children: ReactNode }) {
  useEffect(() => {
    // Another tab of the same browser may still show the other person.
    const c = new BroadcastChannel("record");
    c.onmessage = (e) => { if (e.data !== id) location.reload(); };
    c.postMessage(id);
    return () => c.close();
  }, [id]);
  return <RecordContext value={id}>{children}</RecordContext>;
}

export function ActionForm({ action, submit, children, tone = "primary", onDone, inline, busy = "Saving…", confirm }: {
  action: Action; submit: string; children?: ReactNode; tone?: "primary" | "plain" | "bad"; onDone?: () => void; inline?: boolean; busy?: string; confirm?: string;
}) {
  // The result is announced here, not in an effect: a saved row often leaves the list, and this form with it, before effects run.
  const [state, run, pending] = useActionState(async (prev: Result, fd: FormData) => {
    const r = await action(prev, fd);
    if (r?.ok) say?.(r.ok);
    else if (r?.error && inline) say?.(r.error);
    return r ?? {};
  }, {});
  const record = useContext(RecordContext);
  const [asking, setAsking] = useState(false);
  const form = useRef<HTMLFormElement>(null);
  const done = useRef(onDone);
  done.current = onDone;
  useEffect(() => {
    if (state.ok) { setAsking(false); form.current?.reset(); done.current?.(); }
  }, [state]);
  const cls = `btn btn-${tone} ${inline ? "btn-sm" : ""}`;
  return (
    <form ref={form} action={run} onSubmit={(e) => {
      // React clears a form after its action, even when the answer is an error. Sending it this way keeps what the person typed.
      e.preventDefault();
      const fd = new FormData(e.currentTarget);
      startTransition(() => run(fd));
    }} className={inline ? "inline-block" : "grid gap-4"}>
      {record && <input type="hidden" name="record" value={record} />}
      {children}
      {state.error && <p role="alert" className="rounded-lg bg-bad-soft px-3 py-2 font-semibold text-bad">{state.error}</p>}
      {confirm && !asking ? (
        <button type="button" className={cls} onClick={() => setAsking(true)}>{submit}</button>
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          {confirm && <span className="text-sm font-semibold">{confirm}</span>}
          <button className={cls} disabled={pending} autoFocus={asking}>{pending ? busy : submit}</button>
          {confirm && <button type="button" className="btn btn-plain btn-sm" onClick={() => setAsking(false)}>✕<span className="sr-only">Cancel</span></button>}
        </div>
      )}
    </form>
  );
}

/** A button that opens a form. The dialog closes by itself after a successful save. */
export function FormDialog({ open: label, title, action, submit, children, tone = "plain", small, intro, submitTone = "primary", closeLabel = "Close" }: {
  open: ReactNode; title: string; action: Action; submit: string; children?: ReactNode; tone?: "primary" | "plain" | "bad"; small?: boolean; intro?: ReactNode; submitTone?: "primary" | "bad"; closeLabel?: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [shown, setShown] = useState(false);
  const id = useId();
  useEffect(() => { if (shown) ref.current?.showModal(); }, [shown]);
  const close = () => ref.current?.close();
  return (
    <>
      <button type="button" className={`btn btn-${tone} ${small ? "btn-sm" : ""}`} onClick={() => setShown(true)} aria-haspopup="dialog">{label}</button>
      {shown && (
        <dialog ref={ref} aria-labelledby={id} onClose={() => setShown(false)}>
          <div className="flex items-start justify-between gap-4 border-b border-line px-5 py-4">
            <h2 id={id} className="text-xl font-bold">{title}</h2>
            <button type="button" className="btn btn-plain btn-sm" onClick={close}><X size={18} aria-hidden /><span className="sr-only">{closeLabel}</span></button>
          </div>
          <div className="px-5 py-4">
            {intro && <div className="mb-4">{intro}</div>}
            <ActionForm action={action} submit={submit} tone={submitTone} onDone={close}>{children}</ActionForm>
          </div>
        </dialog>
      )}
    </>
  );
}

export function PrintButton({ label = "Print" }: { label?: string }) {
  return <button type="button" className="btn btn-plain" onClick={() => window.print()}>{label}</button>;
}

/** Submits a filter form as soon as a choice changes. The button is there for keyboards and without JavaScript. */
export function AutoSubmit({ children, className }: { children: ReactNode; className?: string }) {
  return <form className={className} onChange={(e) => { if ((e.target as unknown as HTMLElement).tagName === "SELECT" || (e.target as unknown as HTMLInputElement).type === "date") e.currentTarget.requestSubmit(); }}>{children}</form>;
}
