"use client";
import { useActionState, useState } from "react";
import { logIn } from "@/actions/session";

export function LoginForm({ labels, quick }: { labels?: { user: string; pass: string; go: string; busy: string; show: string }; quick?: { user: string; role: string; name: string } }) {
  const [state, action, pending] = useActionState(logIn, {});
  const [show, setShow] = useState(false);
  if (quick) {
    return (
      <form action={action}>
        <input type="hidden" name="username" value={quick.user} />
        <input type="hidden" name="password" value="demo1234" />
        <button disabled={pending} className="card h-full w-full cursor-pointer px-4 py-3 text-left hover:border-primary disabled:opacity-60">
          <span className="block font-bold text-primary">{quick.role}</span>
          <span className="block text-sm text-muted">{pending ? "…" : quick.name}</span>
        </button>
        {state.error && <p role="alert" className="text-sm text-bad">{state.error}</p>}
      </form>
    );
  }
  return (
    <form action={action} className="grid gap-4">
      <div><label className="label" htmlFor="username">{labels!.user}</label><input className="input" id="username" name="username" autoComplete="username" autoCapitalize="none" spellCheck={false} required /></div>
      <div>
        <label className="label" htmlFor="password">{labels!.pass}</label>
        <input className="input" id="password" name="password" type={show ? "text" : "password"} autoComplete="current-password" required />
        <label className="mt-2 flex min-h-8 w-fit items-center gap-2"><input type="checkbox" className="size-4 accent-[var(--primary)]" onChange={(e) => setShow(e.target.checked)} />{labels!.show}</label>
      </div>
      {state.error && <p role="alert" className="rounded-lg bg-bad-soft px-3 py-2 font-semibold text-bad">{state.error}</p>}
      <button className="btn btn-primary" disabled={pending}>{pending ? labels!.busy : labels!.go}</button>
    </form>
  );
}
