import Link from "next/link";
import type { ReactNode } from "react";

export type Tone = "good" | "warn" | "bad" | "info" | "main";
const TONES: Record<Tone, string> = {
  good: "bg-good-soft text-good", warn: "bg-warn-soft text-warn", bad: "bg-bad-soft text-bad", info: "bg-info-soft text-ink", main: "bg-primary-soft text-primary",
};

export function Badge({ tone = "info", children }: { tone?: Tone; children: ReactNode }) {
  return <span className={`inline-flex items-center whitespace-nowrap rounded-full px-2.5 py-0.5 text-sm font-semibold ${TONES[tone]}`}>{children}</span>;
}

const STATUS_TONE: Record<string, Tone> = {
  Active: "good", Completed: "good", Paid: "good", Approved: "good", Available: "good", Resulted: "good", Final: "good", Signed: "good", Normal: "good", Given: "good", Received: "good", Closed: "info", Delivered: "good",
  Open: "main", Scheduled: "main", Ordered: "main", Submitted: "main", Accepted: "main", "In Progress": "main", Recruiting: "main", "In Review": "main", Reported: "warn",
  Pending: "warn", "Partially Paid": "warn", Occupied: "warn", Collected: "warn", Draft: "warn", High: "bad", Low: "bad", Urgent: "warn", STAT: "bad", Moderate: "warn", OnHold: "warn", Held: "warn", "Partly Received": "warn", "Under Review": "warn", Processed: "main",
  Denied: "bad", Contraindicated: "bad", Major: "bad", Severe: "bad", Emergency: "bad", Rejected: "bad", Locked: "bad", Maintenance: "bad", Refused: "bad", Missed: "bad", Expired: "bad",
};
export function Status({ value, label }: { value?: string | null; label?: string }) {
  return value ? <Badge tone={STATUS_TONE[value] ?? "info"}>{label ?? value}</Badge> : null;
}

export function PageHead({ title, sub, children }: { title: ReactNode; sub?: ReactNode; children?: ReactNode }) {
  return (
    <div className="mb-6 flex flex-wrap items-end justify-between gap-x-6 gap-y-3">
      <div>
        <h1 className="text-2xl font-bold sm:text-3xl">{title}</h1>
        {sub && <p className="mt-1 text-muted">{sub}</p>}
      </div>
      {children && <div className="no-print flex flex-wrap gap-2">{children}</div>}
    </div>
  );
}

export function Card({ title, action, children, flush, id }: { title?: ReactNode; action?: ReactNode; children: ReactNode; flush?: boolean; id?: string }) {
  return (
    <section className="card min-w-0" id={id}>
      {title && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line px-4 py-3">
          <h2 className="text-lg font-bold">{title}</h2>
          {action && <div className="no-print flex flex-wrap gap-2">{action}</div>}
        </div>
      )}
      <div className={flush ? "" : "p-4"}>{children}</div>
    </section>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="px-4 py-6 text-muted">{children}</p>;
}

/** A table on wide screens and a list of labelled cards on phones. An empty heading hides its label. */
export function Table({ caption, head, rows, empty = "Nothing here yet." }: { caption: string; head: string[]; rows: ReactNode[][]; empty?: ReactNode }) {
  if (!rows.length) return <Empty>{empty}</Empty>;
  return (
    <table className="tbl">
      <caption className="sr-only">{caption}</caption>
      <thead>
        <tr>{head.map((h, i) => <th key={i} scope="col">{h || <span className="sr-only">Actions</span>}</th>)}</tr>
      </thead>
      <tbody>
        {rows.map((r, i) => (
          <tr key={i}>{r.map((c, j) => (c === null || c === undefined || c === "" ? <td key={j} data-label={head[j]} /> : <td key={j} data-label={head[j]}><div className="min-w-0 break-words">{c}</div></td>))}</tr>
        ))}
      </tbody>
    </table>
  );
}

export function Facts({ items, cols = 2 }: { items: [ReactNode, ReactNode][]; cols?: 1 | 2 | 3 }) {
  return (
    <dl className={`grid gap-x-6 gap-y-3 ${cols === 3 ? "sm:grid-cols-3" : cols === 2 ? "sm:grid-cols-2" : ""}`}>
      {items.map(([k, v], i) => (
        <div key={i}>
          <dt className="text-sm text-muted">{k}</dt>
          <dd className="font-semibold">{v || "Not recorded"}</dd>
        </div>
      ))}
    </dl>
  );
}

export function Stat({ label, value, note, href, tone }: { label: string; value: ReactNode; note?: ReactNode; href?: string; tone?: "bad" | "warn" }) {
  const body = (
    <>
      <span className="block text-sm font-semibold text-muted">{label}</span>
      <span className={`mt-1 block break-words text-2xl font-bold sm:text-3xl ${tone === "bad" ? "text-bad" : tone === "warn" ? "text-warn" : ""}`}>{value}</span>
      {note && <span className="mt-1 block text-sm text-muted">{note}</span>}
    </>
  );
  return href ? <Link href={href} className="card block p-4 hover:border-primary">{body}</Link> : <div className="card p-4">{body}</div>;
}

export function Tabs({ label, items, current }: { label: string; items: { key: string; label: string; href: string }[]; current: string }) {
  return (
    <nav aria-label={label} className="no-print mb-5 flex flex-wrap gap-1 border-b border-line">
      {items.map((t) => (
        <Link key={t.key} href={t.href} aria-current={t.key === current ? "page" : undefined}
          className={`-mb-px border-b-3 px-3 py-2.5 font-semibold ${t.key === current ? "border-primary text-primary" : "border-transparent text-muted hover:text-ink"}`}>
          {t.label}
        </Link>
      ))}
    </nav>
  );
}

export function Note({ tone = "info", children }: { tone?: Tone; children: ReactNode }) {
  return <div className={`rounded-lg px-4 py-3 ${TONES[tone]}`}>{children}</div>;
}

/** `optional` is the word after a field that can stay empty. An empty string hides it, for filters. */
type FieldBase = { label: string; name: string; hint?: string; required?: boolean; optional?: string };
export function Input({ label, name, hint, required, optional = "optional", ...rest }: FieldBase & React.InputHTMLAttributes<HTMLInputElement>) {
  const id = `${rest.id ?? "f"}-${name}`;
  return (
    <div>
      <label className="label" htmlFor={id}>{label}{!required && optional && rest.type !== "hidden" && <span className="font-normal text-muted"> ({optional})</span>}</label>
      <input className="input" {...rest} id={id} name={name} required={required} aria-describedby={hint ? `${id}-h` : undefined} />
      {hint && <p id={`${id}-h`} className="mt-1 text-sm text-muted">{hint}</p>}
    </div>
  );
}
export type Option = { value: string | number; label: string };
export function Select({ label, name, hint, required, optional = "optional", options, placeholder, ...rest }: FieldBase & { options: (Option | string)[]; placeholder?: string } & React.SelectHTMLAttributes<HTMLSelectElement>) {
  const id = `${rest.id ?? "f"}-${name}`;
  return (
    <div>
      <label className="label" htmlFor={id}>{label}{!required && optional && <span className="font-normal text-muted"> ({optional})</span>}</label>
      <select className="input" defaultValue="" {...rest} id={id} name={name} required={required} aria-describedby={hint ? `${id}-h` : undefined}>
        {placeholder !== undefined && <option value="">{placeholder}</option>}
        {options.map((o) => (typeof o === "string" ? <option key={o}>{o}</option> : <option key={o.value} value={o.value}>{o.label}</option>))}
      </select>
      {hint && <p id={`${id}-h`} className="mt-1 text-sm text-muted">{hint}</p>}
    </div>
  );
}
export function Area({ label, name, hint, required, optional = "optional", ...rest }: FieldBase & React.TextareaHTMLAttributes<HTMLTextAreaElement>) {
  const id = `${rest.id ?? "f"}-${name}`;
  return (
    <div>
      <label className="label" htmlFor={id}>{label}{!required && optional && <span className="font-normal text-muted"> ({optional})</span>}</label>
      <textarea className="input" rows={4} {...rest} id={id} name={name} required={required} aria-describedby={hint ? `${id}-h` : undefined} />
      {hint && <p id={`${id}-h`} className="mt-1 text-sm text-muted">{hint}</p>}
    </div>
  );
}
export const Hidden = ({ name, value }: { name: string; value: string | number }) => <input type="hidden" name={name} value={value} />;
export const Pair = ({ children }: { children: ReactNode }) => <div className="grid gap-4 sm:grid-cols-2">{children}</div>;
export const Stack = ({ children }: { children: ReactNode }) => <div className="grid gap-5">{children}</div>;
