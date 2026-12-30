import Link from "next/link";
import { staff } from "@/lib/auth";
import { q, type Row } from "@/lib/db";
import { dayTime, isDate, today } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { Card, Empty, Hidden, Input, PageHead, Select, Stack, Status, Tabs, Table } from "@/components/ui";

export const metadata = { title: "Audit log" };
const SIZE = 50;
/** What a clinician or patient wrote stays in the chart. The log says that it changed, not what it says. */
const PRIVATE = new Set(["note_text", "instructions", "return_precautions", "medications_on_discharge", "impression", "findings", "symptoms", "ai_notes", "description", "reason", "handled_note", "reaction"]);
const DOING: Record<string, string> = { INSERT: "Added", UPDATE: "Changed", DELETE: "Deleted" };
const words = (s: string) => s.replaceAll("_", " ");
const show = (v: unknown) => (v === null || v === undefined || v === "" ? "empty" : typeof v === "object" ? JSON.stringify(v) : typeof v === "string" && /^\d{4}-\d\d-\d\dT\d\d:\d\d/.test(v) ? dayTime(v) : String(v));
const parse = (s: string | null): Record<string, unknown> => (s ? JSON.parse(s) : {});

function Values({ row }: { row: Row }) {
  const old = parse(row.old_values_json), now = parse(row.new_values_json), change = row.action_type === "UPDATE";
  const keys = Object.keys(row.action_type === "DELETE" ? old : now).filter((k) => change || (row.action_type === "DELETE" ? old : now)[k] !== null).sort();
  if (!keys.length) return null;
  const cell = (k: string, v: unknown) => (PRIVATE.has(k) && v ? <span className="text-muted">Text, kept in the chart</span> : show(v));
  return (
    <details className="mt-1">
      <summary className="link inline-flex min-h-6 cursor-pointer items-center">{change ? keys.map(words).join(", ") : `${keys.length} fields`}</summary>
      <dl className="mt-2 grid gap-2">{keys.map((k) => <div key={k}><dt className="text-sm text-muted">{words(k)}</dt><dd className="break-words">{change ? <><span className="sr-only">from </span>{cell(k, old[k])} <span aria-hidden>→</span><span className="sr-only">to</span> <strong>{cell(k, now[k])}</strong></> : cell(k, (row.action_type === "DELETE" ? old : now)[k])}</dd></div>)}</dl>
    </details>
  );
}
const person = (r: Row) => (r.patient ? <>{r.patient}<span className="block text-sm text-muted">{r.mrn}</span></> : "");
const who = (r: Row) => (r.actor_kind === "Staff" ? <>{r.staff}<span className="block text-sm text-muted">{r.username}</span></>
  : r.actor_kind === "Patient" ? <>{r.portal}<span className="block text-sm text-muted">{r.patient_id && r.patient_id !== r.portal_patient ? "Caregiver, patient portal" : "Patient portal"}</span></>
  : { Visitor: "Not signed in", Anonymous: "Anonymous report", System: "System" }[r.actor_kind as string]);

export default async function Audit({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_audit_logs");
  const { t } = await getT();
  const sp = await searchParams, charts = me.perms.has("view_chart_access_logs");
  const view = sp.view === "charts" && charts ? "charts" : sp.view === "signins" ? "signins" : "changes";
  const page = Math.min(Math.max(1, Math.trunc(Number(sp.page)) || 1), 10000), by = (sp.by ?? "").trim().slice(0, 100), patient = (sp.patient ?? "").trim().slice(0, 100);
  const from = isDate(sp.from) ? sp.from : "", to = isDate(sp.to) ? sp.to : "";
  const like = (s: string) => `%${s.replace(/[%_\\]/g, "\\$&")}%`;
  const params = [by && like(by), patient && like(patient), from || null, to || null, (page - 1) * SIZE];
  const names = "u.username, concat(e.first_name, ' ', e.last_name) AS staff, CASE WHEN p.patient_id IS NOT NULL THEN concat(p.first_name, ' ', p.last_name) END AS patient, p.mrn";
  const filter = (at: string, actor: string) => `($1 = '' OR u.username ILIKE $1 OR concat(e.first_name, ' ', e.last_name) ILIKE $1${actor}) AND ($2 = '' OR p.mrn ILIKE $2 OR concat(p.first_name, ' ', p.last_name) ILIKE $2) AND ($3::date IS NULL OR ${at} >= $3::date) AND ($4::date IS NULL OR ${at} < $4::date + 1)`;
  const kinds = view === "changes" ? await q("SELECT DISTINCT entity_name AS value FROM audit_logs WHERE action_type IN ('INSERT', 'UPDATE', 'DELETE') ORDER BY 1") : [];
  const record = kinds.some((k) => k.value === sp.record) ? sp.record! : "", result = sp.result === "Failed" ? "Failed" : "";
  const rows = view === "charts"
    ? await q(`SELECT l.*, ${names}, count(*) OVER () AS total FROM chart_access_logs l LEFT JOIN users u USING (user_id) LEFT JOIN employees e USING (employee_id) JOIN patients p ON p.patient_id = l.patient_id WHERE ${filter("accessed_at", "")} ORDER BY accessed_at DESC, chart_access_id DESC LIMIT ${SIZE} OFFSET $5`, params)
    : await q(`SELECT a.*, ${names}, concat(c.first_name, ' ', c.last_name) AS portal, c.patient_id AS portal_patient, count(*) OVER () AS total,
          CASE a.entity_name WHEN 'users' THEN (SELECT x.username FROM users x WHERE x.user_id = a.entity_pk) WHEN 'patient_accounts' THEN (SELECT x.username FROM patient_accounts x WHERE x.patient_account_id = a.entity_pk) END AS account
        FROM audit_logs a LEFT JOIN users u ON u.user_id = a.actor_user_id LEFT JOIN employees e USING (employee_id) LEFT JOIN patient_accounts pa ON pa.patient_account_id = a.actor_account_id LEFT JOIN patients c ON c.patient_id = pa.patient_id LEFT JOIN patients p ON p.patient_id = a.patient_id
        WHERE ${filter("event_time", " OR concat(c.first_name, ' ', c.last_name) ILIKE $1 OR ($7 AND a.action_type LIKE 'SIGN%' AND EXISTS (SELECT 1 FROM users x WHERE a.entity_name = 'users' AND x.user_id = a.entity_pk AND x.username ILIKE $1 UNION ALL SELECT 1 FROM patient_accounts x WHERE a.entity_name = 'patient_accounts' AND x.patient_account_id = a.entity_pk AND x.username ILIKE $1))")}
          AND (a.action_type LIKE 'SIGN%') = $7 AND ($6 = '' OR CASE WHEN $7 THEN a.status ELSE a.entity_name END = $6) ORDER BY audit_id DESC LIMIT ${SIZE} OFFSET $5`, [...params, view === "signins" ? result : record, view === "signins"]);
  const total = rows[0]?.total ?? 0, filtered = !!(by || patient || from || to || record || result);
  const link = (n: number) => `?${new URLSearchParams(Object.entries({ view, by, patient, from, to, record, result, page: String(n) }).filter(([, v]) => v))}`;
  const none = filtered ? "Nothing matches this search." : "Nothing has been recorded since the last reset.";
  return (
    <>
      <PageHead title={t("Audit log")} sub="Nobody can change or delete an entry. The demo starts a new log every night." />
      <Tabs label="Audit log" current={view} items={[{ key: "changes", label: "Changes", href: "?" }, { key: "signins", label: "Sign-ins", href: "?view=signins" }, ...(charts ? [{ key: "charts", label: "Who opened a record", href: "?view=charts" }] : [])]} />
      <Stack>
        <Card>
          <form role="search" key={link(0)} className="grid gap-4">
            {view !== "changes" && <Hidden name="view" value={view} />}
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
              <Input label="Who" name="by" optional="" defaultValue={by} placeholder="Name or username" />
              {view !== "signins" && <Input label="Patient" name="patient" optional="" defaultValue={patient} placeholder="Name or record number" />}
              {view === "changes" && <Select label="Kind of record" name="record" optional="" placeholder="All" defaultValue={record} options={kinds.map((k) => ({ value: k.value, label: words(k.value) }))} />}
              {view === "signins" && <Select label="Result" name="result" optional="" placeholder="All" defaultValue={result} options={["Failed"]} />}
              <Input label="From" name="from" type="date" optional="" max={today()} defaultValue={from} /><Input label="To" name="to" type="date" optional="" max={today()} defaultValue={to} />
            </div>
            <div className="flex flex-wrap gap-2"><button className="btn btn-primary">Search</button>{filtered && <Link className="btn btn-plain" href={view === "changes" ? "?" : `?view=${view}`}>Clear</Link>}</div>
          </form>
        </Card>
        <p role="status" className="text-muted">{total} {total === 1 ? "entry" : "entries"}</p>
        <Card flush>{!rows.length ? <Empty>{none}</Empty>
          : view === "charts" ? <Table caption="Who opened a record" head={["When", "Who", "Patient", "What they saw"]} rows={rows.map((r) => [dayTime(r.accessed_at), <>{r.staff}<span className="block text-sm text-muted">{r.username}</span></>, person(r), r.section_viewed])} />
          : view === "signins" ? <Table caption="Sign-ins" head={["When", "Account", "What", "Result"]} rows={rows.map((r) => [dayTime(r.event_time), r.account ?? "Unknown name", r.action_type === "SIGN OUT" ? "Signed out" : "Sign-in", <span key="s"><Status value={r.status === "Failed" ? "Denied" : "Completed"} label={r.status === "Failed" ? "Failed" : "Worked"} />{r.status === "Failed" && <span className="mt-1 block text-sm">{String(parse(r.new_values_json).reason ?? "")}</span>}</span>])} />
          : <Table caption="Changes" head={["When", "Who", "What", "Patient", "Details"]} rows={rows.map((r) => [dayTime(r.event_time), who(r), <>{DOING[r.action_type] ?? r.action_type}<span className="block text-sm text-muted">{words(r.entity_name)} {r.entity_pk}</span></>, person(r), <Values key="v" row={r} />])} />}</Card>
        {total > SIZE && <nav aria-label="Pages" className="flex items-center gap-3">{page > 1 && <Link className="btn btn-plain" href={link(page - 1)}>Newer</Link>}<span>Page {page} of {Math.ceil(total / SIZE)}</span>{page * SIZE < total && <Link className="btn btn-plain" href={link(page + 1)}>Older</Link>}</nav>}
      </Stack>
    </>
  );
}
