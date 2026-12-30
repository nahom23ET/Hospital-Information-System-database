import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { closeRequest } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Badge, Card, Hidden, Input, PageHead, Status, Table, Tabs } from "@/components/ui";

export const metadata = { title: "Requests" };
export default async function Requests({ searchParams }: { searchParams: Search }) {
  const me = await staff("create_appointments");
  const { t } = await getT();
  const done = (await searchParams).view === "done";
  const rows = await q(
    `SELECT r.*, v.provider_name, d.department_name, a.appt_datetime, u.username, pt.patient_id, pt.mrn
     FROM appointment_requests r LEFT JOIN v_provider v USING (provider_id) LEFT JOIN departments d ON d.department_id = r.department_id LEFT JOIN appointments a USING (appointment_id) LEFT JOIN users u ON u.user_id = r.handled_by_user_id
     LEFT JOIN LATERAL (SELECT patient_id, mrn FROM patients p WHERE p.deleted_at IS NULL AND p.dob = r.dob AND lower(p.first_name || ' ' || p.last_name) = lower(r.full_name) ORDER BY 1 LIMIT 1) pt ON true
     WHERE (r.status = 'New') <> $1 ORDER BY CASE WHEN $1 THEN r.handled_at END DESC, r.created_at LIMIT 200`, [done]);
  return (
    <><PageHead title={t("Requests")} sub="People who asked for an appointment on the public site." />
      <Tabs label="Requests" current={done ? "done" : "new"} items={[{ key: "new", label: "Waiting", href: "?" }, { key: "done", label: "Answered", href: "?view=done" }]} />
      <Card flush><Table caption="Appointment requests" empty={done ? "Nothing answered yet." : "Nobody is waiting for an answer."} head={["Person", "Needs", "Wants", done ? "Answer" : "Record", ...(done ? [] : [""])]} rows={rows.map((r) => {
        const book = new URLSearchParams({ request: r.request_id, ...(r.patient_id ? { patient: r.patient_id } : {}), ...(r.provider_id ? { provider: r.provider_id } : {}), ...(r.visit_kind === "Video" ? { kind: "Video" } : {}) });
        return [
          <><strong>{r.full_name}</strong><span className="block text-sm text-muted">Born {day(r.dob)}, {r.phone}</span><span className="block text-sm text-muted">Speaks {r.preferred_language}. Asked {dayTime(r.created_at)}</span></>,
          <span key="n" className="whitespace-pre-line">{r.reason}</span>,
          <>{r.provider_name ?? r.department_name ?? "Any department"}<span className="block text-sm text-muted">{{ Any: "Any time", Morning: "Mornings", Afternoon: "Afternoons" }[r.best_time as string]}</span>{r.visit_kind === "Video" && <Badge>Video</Badge>}</>,
          done ? <><Status value={r.status === "Booked" ? "Scheduled" : "Closed"} label={r.status} /><span className="mt-1 block text-sm">{r.appt_datetime ? dayTime(r.appt_datetime) : r.handled_note}</span><span className="block text-sm text-muted">{r.username}</span></>
            : r.patient_id ? <><Badge tone="good">Known patient</Badge><span className="mt-1 block text-sm">{r.mrn}</span></> : <Badge tone="warn">Not registered</Badge>,
          ...(done ? [] : [<div key="a" className="flex flex-wrap gap-2">
            {!r.patient_id && me.perms.has("create_patients") && <Link className="btn btn-plain btn-sm" href={`/staff/patients/new?request=${r.request_id}`}>Register</Link>}
            <Link className="btn btn-primary btn-sm" href={`/staff/appointments/new?${book}`}>Book<span className="sr-only"> for {r.full_name}</span></Link>
            <FormDialog small open="Close" title={`Close the request of ${r.full_name}`} action={closeRequest} submit="Close request"><Hidden name="id" value={r.request_id} /><Input label="What happened" name="note" required maxLength={255} /></FormDialog>
          </div>])];
      })} /></Card></>
  );
}
