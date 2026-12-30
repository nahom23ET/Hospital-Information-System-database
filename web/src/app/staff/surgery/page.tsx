import { Check } from "lucide-react";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { addDays, dayTime, longDay, time, today } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { doctors, openVisits } from "@/lib/options";
import { bookSurgery, cancelSurgery, surgeryStep } from "@/actions/hospital";
import { ActionForm, FormDialog } from "@/components/client";
import { Card, Empty, Hidden, Input, PageHead, Pair, Select, Stack, Status } from "@/components/ui";

export const metadata = { title: "Surgery" };
export default async function Surgery() {
  const me = await staff("view_surgery");
  const { t } = await getT();
  const edit = me.perms.has("manage_surgery_schedule");
  const [rows, visits, rooms, docs] = await Promise.all([
    q(`SELECT s.*, p.first_name, p.last_name, p.mrn, v.provider_name, r.room_number, f.facility_name, k.sign_in_at, k.time_out_at, k.sign_out_at,
         (SELECT string_agg(e2.first_name || ' ' || e2.last_name || ', ' || lower(t.team_role), '; ') FROM surgical_case_team t JOIN employees e2 USING (employee_id) WHERE t.surgical_case_id = s.surgical_case_id) AS team
       FROM surgical_cases s JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) JOIN rooms r ON r.room_id = s.room_id LEFT JOIN facilities f ON f.facility_id = r.facility_id LEFT JOIN v_provider v ON v.provider_id = s.primary_surgeon_id LEFT JOIN surgical_checklists k USING (surgical_case_id)
       WHERE scheduled_start > localtimestamp - interval '14 days' OR s.status = 'In Progress' ORDER BY scheduled_start`),
    edit ? openVisits() : [], edit ? q("SELECT room_id AS value, 'OR ' || room_number || ', ' || facility_name AS label FROM rooms JOIN facilities USING (facility_id) WHERE room_type = 'OR' AND status <> 'Maintenance' ORDER BY 2") : [], edit ? doctors() : [],
  ]);
  const now = today(), live = rows.filter((r) => ["Scheduled", "In Progress"].includes(r.status)), past = rows.filter((r) => !live.includes(r)).reverse();
  const days = [...new Set(live.map((r) => r.scheduled_start.slice(0, 10) as string))];
  const step = (r: (typeof rows)[number], name: string, label: string) => <ActionForm inline action={surgeryStep} submit={label}><Hidden name="case" value={r.surgical_case_id} /><Hidden name="step" value={name} /></ActionForm>;
  const mark = (label: string, at?: string) => <li className={`flex items-center gap-1.5 ${at ? "font-semibold text-good" : "text-muted"}`}>{at ? <Check size={18} aria-hidden /> : <span aria-hidden className="size-4 rounded-full border-2 border-line-strong" />}{label}{at ? ` ${time(at)}` : <span className="sr-only"> not done</span>}</li>;
  const card = (r: (typeof rows)[number]) => <li key={r.surgical_case_id} className="card p-4">
    <div className="flex flex-wrap items-center gap-2"><strong className="num">{time(r.scheduled_start)} to {time(r.scheduled_end)}</strong><Status value={r.status} />{r.priority !== "Elective" && <Status value={r.priority} />}<span className="text-muted">OR {r.room_number}, {r.facility_name}</span></div>
    <h3 className="mt-1 text-lg font-bold">{r.procedure_name}{r.body_side && r.body_side !== "Not applicable" && `, ${r.body_side.toLowerCase()} side`}</h3>
    <p>{r.first_name} {r.last_name} <span className="text-muted">{r.mrn}</span>. Surgeon: {r.provider_name}.</p>{r.team && <p className="text-sm text-muted">{r.team}</p>}{r.cancel_reason && <p className="text-sm">Cancelled: {r.cancel_reason}</p>}
    {r.status !== "Cancelled" && <ol className="mt-3 flex flex-wrap gap-x-5 gap-y-1 text-sm" aria-label="Safety checklist">{mark("Sign-in", r.sign_in_at)}{mark("Time-out", r.time_out_at)}{mark("Started", r.actual_start)}{mark("Sign-out", r.sign_out_at)}{mark("Finished", r.actual_end)}</ol>}
    {edit && live.includes(r) && <div className="no-print mt-3 flex flex-wrap gap-2">
      {!r.sign_in_at ? step(r, "sign_in", "Record sign-in") : !r.time_out_at ? step(r, "time_out", "Record time-out") : r.status === "Scheduled" ? step(r, "start", "Start surgery") : !r.sign_out_at ? <FormDialog small tone="primary" open="Record sign-out" title="Sign-out" action={surgeryStep} submit="Record sign-out"><Hidden name="case" value={r.surgical_case_id} /><Hidden name="step" value="sign_out" /><label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="counts" required className="size-5" />Instrument, sponge and needle counts are right</label></FormDialog> : step(r, "complete", "Finish surgery")}
      {r.status === "Scheduled" && <FormDialog small open="Cancel" title="Cancel this surgery" action={cancelSurgery} submit="Cancel surgery" submitTone="bad"><Hidden name="case" value={r.surgical_case_id} /><Input label="Reason" name="reason" required maxLength={255} /></FormDialog>}
    </div>}
  </li>;
  return (
    <>
      <PageHead title={t("Surgery")} sub="The safety checklist must be complete before a surgery can start or finish.">{edit && <FormDialog open="Book a surgery" title="Book a surgery" tone="primary" action={bookSurgery} submit="Book">
        <Select label="Patient" name="visit" required placeholder="Choose a patient with an open visit" options={visits} /><Input label="Surgery" name="procedure" required maxLength={255} />
        <Pair><Select label="Side" name="side" required defaultValue="Not applicable" options={["Left", "Right", "Both", "Not applicable"]} /><Select label="Priority" name="priority" required defaultValue="Elective" options={["Elective", "Urgent", "Emergency"]} /></Pair>
        <Select label="Surgeon" name="surgeon" required placeholder="Choose" defaultValue={me.providerId ?? ""} options={docs} /><Select label="Operating room" name="room" required placeholder="Choose" options={rooms as never} />
        <Pair><Input label="Start" name="start" type="datetime-local" required defaultValue={`${addDays(now, 1)}T08:00`} /><Input label="Length in minutes" name="minutes" type="number" min={15} max={900} step={15} required defaultValue={90} /></Pair>
      </FormDialog>}</PageHead>
      <Stack>
        {!live.length && <Card><Empty>No surgeries are planned.</Empty></Card>}
        {days.map((d) => <section key={d} aria-label={longDay(d)}><h2 className="mb-3 text-lg font-bold">{d === now ? "Today" : longDay(d)}</h2><ul className="grid gap-3">{live.filter((r) => r.scheduled_start.startsWith(d)).map(card)}</ul></section>)}
        {past.length > 0 && <section aria-labelledby="past"><h2 id="past" className="mb-3 text-lg font-bold">Last 14 days</h2><ul className="grid gap-3">{past.map((r) => <li key={r.surgical_case_id} className="card flex flex-wrap items-center gap-2 p-4"><Status value={r.status} /><strong>{r.procedure_name}</strong><span>{r.first_name} {r.last_name}</span><span className="text-muted">{dayTime(r.scheduled_start)}, {r.provider_name}</span>{r.cancel_reason && <span className="text-muted">{r.cancel_reason}</span>}</li>)}</ul></section>}
      </Stack>
    </>
  );
}
