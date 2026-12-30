"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { Activity, BedDouble, Building2, CalendarDays, ClipboardList, Droplet, FileText, FlaskConical, HeartPulse, Home, LayoutDashboard, LogOut, Menu, MessageSquare, Microscope, Pill, Receipt, Scissors, Settings2, ShieldAlert, ShieldCheck, Syringe, TriangleAlert, UserRound, Users, Wallet, X, Scan } from "lucide-react";
import { logOut, savePrefs } from "@/actions/session";

const ICONS = { home: Home, patients: Users, calendar: CalendarDays, alert: TriangleAlert, meds: Syringe, pill: Pill, lab: FlaskConical, image: Scan, bed: BedDouble, surgery: Scissors, blood: Droplet, billing: Receipt, message: MessageSquare, chart: LayoutDashboard, staff: UserRound, pay: Wallet, shield: ShieldCheck, safety: ShieldAlert, research: Microscope, health: HeartPulse, doc: FileText, activity: Activity, building: Building2, list: ClipboardList };
export type NavItem = { href: string; label: string; icon: keyof typeof ICONS; count?: number };
export type Labels = { menu: string; close: string; signOut: string; display: string; theme: string; light: string; dark: string; system: string; textSize: string; normal: string; large: string; xlarge: string; language: string; skip: string; demo: string; main: string };
export type Prefs = { theme: string; text: string; lang: string };

export function DisplaySettings({ prefs, t, compact }: { prefs: Prefs; t: Labels; compact?: boolean }) {
  const ref = useRef<HTMLDialogElement>(null);
  const choose = (k: keyof Prefs, v: string) => {
    if (k === "theme") {
      document.documentElement.dataset.pref = v;
      document.documentElement.dataset.theme = v === "system" ? (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light") : v;
    }
    if (k === "text") document.documentElement.dataset.text = v;
    void savePrefs(k, v);
  };
  const group = (k: keyof Prefs, legend: string, options: [string, string][]) => (
    <fieldset>
      <legend className="label">{legend}</legend>
      <div className="flex flex-wrap gap-2">
        {options.map(([v, l]) => (
          <label key={v} className="btn btn-plain has-checked:border-primary has-checked:bg-primary-soft">
            <input type="radio" name={k} value={v} defaultChecked={prefs[k] === v} onChange={() => choose(k, v)} className="size-4 accent-[var(--primary)]" />
            <span lang={k === "lang" ? v : undefined}>{l}</span>
          </label>
        ))}
      </div>
    </fieldset>
  );
  return (
    <>
      <button type="button" className="btn btn-plain btn-sm" onClick={() => ref.current?.showModal()} aria-haspopup="dialog"><Settings2 size={18} aria-hidden /><span className={compact ? "sr-only" : "max-sm:sr-only"}>{t.display}</span></button>
      <dialog ref={ref} aria-labelledby="display-title">
        <div className="flex items-center justify-between border-b border-line px-5 py-4">
          <h2 id="display-title" className="text-xl font-bold">{t.display}</h2>
          <button type="button" className="btn btn-plain btn-sm" onClick={() => ref.current?.close()}><X size={18} aria-hidden /><span className="sr-only">{t.close}</span></button>
        </div>
        <div className="grid gap-5 px-5 py-4">
          {group("lang", t.language, [["en", "English"], ["es", "Español"], ["fr", "Français"]])}
          {group("theme", t.theme, [["light", t.light], ["dark", t.dark], ["system", t.system]])}
          {group("text", t.textSize, [["normal", t.normal], ["large", t.large], ["xlarge", t.xlarge]])}
        </div>
      </dialog>
    </>
  );
}

export function Shell({ brand, who, role, groups, prefs, t, children, extra }: {
  brand: string; who: string; role: string; groups: { title?: string; items: NavItem[] }[]; prefs: Prefs; t: Labels; children: ReactNode; extra?: ReactNode;
}) {
  const path = usePathname();
  const [open, setOpen] = useState(false);
  const menu = useRef<HTMLDialogElement>(null);
  useEffect(() => { menu.current?.close(); }, [path]);
  useEffect(() => { if (open) menu.current?.showModal(); }, [open]);
  const root = groups[0].items[0].href;
  const active = (href: string) => (href === root ? path === href : path === href || path.startsWith(href + "/"));
  const nav = (
    <div className="grid gap-5">
      {groups.map((g, i) => (
        <div key={i}>
          {g.title && <p className="mb-1 px-3 text-sm font-semibold text-muted">{g.title}</p>}
          <ul className="grid gap-0.5">
            {g.items.map((n) => {
              const Icon = ICONS[n.icon];
              return (
                <li key={n.href}>
                  <Link href={n.href} aria-current={active(n.href) ? "page" : undefined}
                    className={`flex min-h-11 items-center gap-3 rounded-lg px-3 py-2 font-semibold ${active(n.href) ? "bg-primary-soft text-primary" : "text-ink hover:bg-raised"}`}>
                    <Icon size={20} aria-hidden className="shrink-0" /><span className="min-w-0 flex-1">{n.label}</span>
                    {!!n.count && <span className="rounded-full bg-bad-soft px-2 text-sm text-bad">{n.count}</span>}
                  </Link>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </div>
  );
  const account = (
    <div className="flex items-center justify-between gap-2 border-t border-line pt-4">
      <p className="min-w-0 px-1 leading-tight"><span className="block truncate font-semibold">{who}</span><span className="text-sm text-muted">{role}</span></p>
      <form action={logOut}><button className="btn btn-plain btn-sm"><LogOut size={18} aria-hidden /><span className="sr-only">{t.signOut}</span></button></form>
    </div>
  );
  return (
    <>
      <a href="#main" className="btn btn-primary fixed left-3 top-3 z-50 -translate-y-24 focus:translate-y-0">{t.skip}</a>
      <aside aria-label={t.demo.split(".")[0]} className="no-print bg-warn-soft px-4 py-1.5 text-center text-sm lg:sticky lg:top-0 lg:z-20 lg:h-[2.1rem] font-semibold text-warn">{t.demo}</aside>
      <header className="app-bar sticky top-0 z-30 flex items-center justify-between gap-2 border-b border-line bg-surface px-4 py-2 lg:hidden">
        <button type="button" className="btn btn-plain btn-sm" onClick={() => setOpen(true)} aria-haspopup="dialog"><Menu size={20} aria-hidden />{t.menu}</button>
        <Link href={root} className="flex items-center gap-2 font-bold"><Mark />{brand}</Link>
        <DisplaySettings prefs={prefs} t={t} />
      </header>
      {open && (
        <dialog ref={menu} aria-label={t.main} onClose={() => setOpen(false)} className="m-0 h-dvh max-h-dvh w-80 rounded-none border-y-0 border-l-0" style={{ margin: 0, maxHeight: "100dvh", borderRadius: 0 }}>
          <div className="grid gap-4 p-4">
            <button type="button" className="btn btn-plain btn-sm justify-self-end" onClick={() => menu.current?.close()}><X size={18} aria-hidden />{t.close}</button>
            <nav aria-label={t.main}>{nav}</nav>
            {account}
          </div>
        </dialog>
      )}
      <div className="lg:grid lg:grid-cols-[17rem_minmax(0,1fr)]">
        <nav aria-label={t.main} className="sticky top-[2.1rem] hidden h-[calc(100dvh-2.1rem)] flex-col gap-3 self-start border-r border-line bg-surface p-4 lg:flex">
          <Link href={root} className="flex items-center gap-2 px-2 text-lg font-bold"><Mark />{brand}</Link>
          <div className="-mx-1 min-h-0 flex-1 overflow-y-auto px-1 py-1">{nav}</div>
          <DisplaySettings prefs={prefs} t={t} />
          {account}
        </nav>
        <main id="main" tabIndex={-1} className="mx-auto w-full max-w-6xl px-4 py-6 pb-28 outline-none sm:px-6 lg:px-8">{children}</main>
      </div>
      {extra}
    </>
  );
}

export function Mark() {
  return <svg width="28" height="28" viewBox="0 0 28 28" aria-hidden><rect width="28" height="28" rx="7" fill="var(--primary)" /><path d="M11.5 6h5v5.5H22v5h-5.5V22h-5v-5.5H6v-5h5.5z" fill="var(--primary-ink)" /></svg>;
}
