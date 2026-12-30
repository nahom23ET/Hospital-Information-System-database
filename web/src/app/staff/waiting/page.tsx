import Link from "next/link";
import { saw } from "@/lib/access";
import { staff } from "@/lib/auth";
import { q, type Row } from "@/lib/db";
import { age, time } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { leaveWaiting, seePatient } from "@/actions/hospital";
import { recordVitals } from "@/actions/care";
import { ActionForm, FormDialog } from "@/components/client";
import { Refresh } from "@/components/video-client";
import { readings, VitalFields } from "@/components/vitals";
import { Badge, Card, Empty, Facts, Hidden, PageHead, Select, Stack } from "@/components/ui";

export const metadata = { title: "Waiting room" };
const wait = (min: number) => (min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${min % 60} min`);

export default async function Waiting() {
  const me = await staff("view_appointments", "record_vitals");
  const { t } = await getT();
  const can = (p: string) => me.perms.has(p), clinical = can("view_encounters"), doctor = me.providerId !== null && can("create_encounters");
  const [rows, rooms] = await Promise.all([
    q(`SELECT w.*, p.first_name, p.last_name, p.mrn, p.dob, p.preferred_language, d.department_name, pr.provider_name, to_jsonb(v.*) AS vitals, v.recorded_at, concat(em.first_name, ' ', em.last_name) AS taken_by,
         floor(extract(epoch FROM localtimestamp - w.checkin_time) / 60)::int AS minutes,
         (SELECT string_agg(al.allergen_name, ', ') FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE pa.patient_id = w.patient_id AND pa.status = 'Active') AS allergies
       FROM v_waiting_room w JOIN patients p USING (patient_id) LEFT JOIN departments d USING (department_id) LEFT JOIN v_provider pr ON pr.provider_id = w.provider_id
       LEFT JOIN LATERAL (SELECT * FROM vital_signs WHERE checkin_id = w.checkin_id ORDER BY vital_id DESC LIMIT 1) v ON true LEFT JOIN employees em ON em.employee_id = v.recorded_by_employee_id
       WHERE w.stage <> 'Done' ORDER BY array_position(ARRAY['High','Medium','Low'], w.triage_level) NULLS LAST, w.checkin_time`),
    doctor ? q("SELECT room_id AS value, 'Room ' || room_number || ', ' || department_name AS label FROM rooms JOIN departments USING (department_id) WHERE rooms.status = 'Available' AND room_type = 'Exam' ORDER BY 2") : [],
  ]);
  if (clinical) await saw(me, rows.filter((r) => r.vitals).map((r) => r.patient_id), "Vital signs in the waiting room");
  const at = (s: string) => rows.filter((r) => r.stage === s), nurse = at("Nurse"), ready = at("Ready"), seen = at("With doctor");

  const person = (w: Row) => {
    const name = `${w.first_name} ${w.last_name}`, waiting = w.stage !== "With doctor", other = w.provider_id && w.provider_id !== me.providerId;
    return (
      <li key={w.checkin_id} className="border-b border-line px-4 py-4 last:border-0">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          {can("view_patients") ? <Link className="link text-lg font-bold" href={`/staff/patients/${w.patient_id}`}>{name}</Link> : <strong className="text-lg">{name}</strong>}
          {waiting && w.triage_level && <Badge tone={w.triage_level === "High" ? "bad" : w.triage_level === "Medium" ? "warn" : "info"}>{w.triage_level} urgency</Badge>}
        </div>
        <p className="text-sm text-muted">{w.mrn}, {age(w.dob)} years. {w.department_name}{w.provider_name && `, ${w.provider_name}`}. Here since {time(w.checkin_time)}{waiting && ` (${wait(w.minutes)})`}{w.preferred_language && w.preferred_language !== "English" && `. Speaks ${w.preferred_language}`}</p>
        {w.symptoms && <p className="mt-2 max-w-prose">{w.symptoms}</p>}
        {clinical && w.allergies && <p className="mt-1 font-semibold text-bad">Allergies: {w.allergies}</p>}
        {clinical && w.vitals && <div className="mt-3 rounded-lg border border-line p-3"><Facts cols={3} items={readings(w.vitals, age(w.dob)).filter(([, r]) => r)} /><p className="mt-3 text-sm text-muted">Taken by {w.taken_by} at {time(w.recorded_at)}</p></div>}
        <div className="mt-3 flex flex-wrap gap-2">
          {waiting && doctor && !other && <FormDialog small tone={w.stage === "Ready" ? "primary" : "plain"} open={w.stage === "Ready" ? "See patient" : "See now, before vital signs"} title={`Start the visit of ${name}`} action={seePatient} submit="Start visit"><Hidden name="checkin" value={w.checkin_id} /><Select label="Room" name="room" placeholder="No room yet" options={rooms as never} /></FormDialog>}
          {waiting && can("record_vitals") && <FormDialog small tone={w.stage === "Nurse" && !doctor ? "primary" : "plain"} open={w.stage === "Nurse" ? "Take vital signs" : "Take them again"} title={`Vital signs of ${name}`} action={recordVitals} submit="Save" intro={clinical && w.allergies && <p className="font-semibold text-bad">Allergies: {w.allergies}</p>}><Hidden name="checkin" value={w.checkin_id} /><VitalFields /><Select label="How urgent" name="triage" required defaultValue={w.triage_level ?? "Low"} options={["Low", "Medium", "High"]} hint="Dangerous numbers set this to High." /></FormDialog>}
          {!waiting && clinical && <Link className="btn btn-plain btn-sm" href={`/staff/visits/${w.encounter_id}`}>Open visit</Link>}
          {waiting && can("edit_patients") && !doctor && <ActionForm inline tone="plain" action={leaveWaiting} submit="Left without being seen" confirm="Sure?"><Hidden name="checkin" value={w.checkin_id} /></ActionForm>}
        </div>
      </li>
    );
  };
  const list = (title: string, items: Row[], none: string) => <Card key={title} flush title={`${title} (${items.length})`}>{items.length ? <ul>{items.map(person)}</ul> : <Empty>{none}</Empty>}</Card>;
  const first = list("Waiting for a nurse", nurse, "Nobody is waiting for vital signs."), second = list("Ready for the doctor", ready, "Nobody is ready yet. Patients move here when their vital signs are saved.");
  return (
    <>
      <PageHead title={t("Waiting room")} sub="Check in, vital signs, then the doctor.">{can("edit_patients") && <Link className="btn btn-primary" href="/staff/waiting/new">Check in a walk-in</Link>}</PageHead>
      <Stack>
        <p role="status" className="sr-only">{nurse.length} waiting for a nurse, {ready.length} ready for the doctor</p>
        <Refresh every={15} again="Check again" />
        {doctor ? [second, first] : [first, second]}
        {list("With a doctor", seen, "Nobody right now.")}
        {clinical && <p className="text-sm text-muted">High and Low compare with the usual resting range for adults. Red numbers would score 3 in NEWS2, a hospital early warning score. For anyone under 16, only temperature and oxygen are compared.</p>}
      </Stack>
    </>
  );
}
