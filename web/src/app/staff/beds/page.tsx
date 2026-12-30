import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { openVisits } from "@/lib/options";
import { assignBed } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Card, Hidden, Input, PageHead, Select, Stack, Stat, Status } from "@/components/ui";

export const metadata = { title: "Bed board" };
export default async function Beds() {
  const me = await staff("view_beds");
  const { t } = await getT();
  const edit = me.perms.has("assign_beds");
  const [beds, visits] = await Promise.all([
    q(`SELECT b.*, r.room_number, r.room_type, d.department_name, f.facility_name, e.encounter_id, e.admit_datetime, p.first_name, p.last_name, p.mrn FROM beds b JOIN rooms r USING (room_id) LEFT JOIN departments d USING (department_id) LEFT JOIN facilities f ON f.facility_id = r.facility_id
       LEFT JOIN bed_assignments a ON a.bed_id = b.bed_id AND a.released_at IS NULL LEFT JOIN encounters e USING (encounter_id) LEFT JOIN patients p USING (patient_id) WHERE b.deleted_at IS NULL ORDER BY department_name, room_number, bed_label`),
    edit ? openVisits() : [],
  ]);
  const wards = new Map<string, typeof beds>();
  for (const b of beds) { const k = [b.department_name, b.facility_name].filter(Boolean).join(", "); wards.set(k, [...(wards.get(k) ?? []), b]); }
  const n = (s: string) => beds.filter((b) => b.status === s).length;
  return (
    <>
      <PageHead title={t("Bed board")} />
      <Stack>
        <div className="grid grid-cols-2 gap-4 sm:grid-cols-4"><Stat label="Free" value={n("Available")} /><Stat label="In use" value={n("Occupied")} /><Stat label="Out of service" value={n("Maintenance")} /><Stat label="Full" value={`${Math.round((n("Occupied") / Math.max(beds.length, 1)) * 100)}%`} /></div>
        {[...wards].map(([ward, list]) => <Card key={ward} title={ward} action={<span className="text-muted">{list.filter((b) => b.status === "Available").length} of {list.length} free</span>}>
          <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">{list.map((b) => <li key={b.bed_id} className={`rounded-lg border p-3 ${b.status === "Available" ? "border-dashed border-line-strong" : "border-line bg-info-soft"}`}>
            <div className="flex items-center justify-between gap-2"><strong>Room {b.room_number}, {b.bed_label}</strong><Status value={b.status} label={b.status === "Available" ? "Free" : b.status === "Occupied" ? "In use" : "Out of service"} /></div>
            <p className="text-sm text-muted">{b.room_type}</p>
            {b.encounter_id ? <><p className="mt-2 font-semibold">{me.perms.has("view_encounters") ? <Link className="link" href={`/staff/visits/${b.encounter_id}`}>{b.first_name} {b.last_name}</Link> : `${b.first_name} ${b.last_name}`}</p><p className="text-sm text-muted">{b.mrn}, since {day(b.admit_datetime)}</p></>
              : b.status === "Available" && edit && <div className="mt-2"><FormDialog small open={<>Assign<span className="sr-only"> room {b.room_number}, {b.bed_label}</span></>} title={`Room ${b.room_number}, ${b.bed_label}`} action={assignBed} submit="Assign bed" intro="If the patient already has a bed, that bed becomes free."><Hidden name="bed" value={b.bed_id} /><Select label="Patient" name="visit" required placeholder="Choose a patient with an open visit" options={visits} /><Input label="Reason for a move" name="reason" maxLength={255} /></FormDialog></div>}
          </li>)}</ul>
        </Card>)}
      </Stack>
    </>
  );
}
