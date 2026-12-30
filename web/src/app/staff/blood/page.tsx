import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { coworkers } from "@/lib/options";
import { giveBlood } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Card, Hidden, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Blood bank" };
export default async function Blood() {
  const me = await staff("manage_blood_bank");
  const { t } = await getT();
  const [units, given, people, open] = await Promise.all([
    q("SELECT u.*, f.facility_name, (u.expires_at <= localtimestamp) AS expired FROM blood_units u JOIN facilities f USING (facility_id) ORDER BY (u.status = 'Available') DESC, expires_at"),
    q("SELECT t.*, u.unit_number, u.component, p.first_name, p.last_name, p.mrn FROM transfusions t JOIN blood_units u USING (blood_unit_id) JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) ORDER BY started_at DESC LIMIT 20"),
    coworkers(me.employeeId),
    // Only patients this unit is safe for are offered. The database checks again.
    q(`SELECT u.blood_unit_id, e.encounter_id AS value, p.last_name || ', ' || p.first_name || ' (' || p.mrn || '), type ' || b.abo_group || ' ' || lower(b.rh_factor) AS label
       FROM blood_units u CROSS JOIN encounters e JOIN patients p USING (patient_id) JOIN patient_blood_types b USING (patient_id) WHERE u.status = 'Available' AND e.status = 'Open' AND e.deleted_at IS NULL AND blood_compatible(u.component, u.abo_group, u.rh_factor, b.abo_group, b.rh_factor) ORDER BY 3`),
  ]);
  return (
    <><PageHead title={t("Blood bank")} sub="Only patients with a matching blood type are offered for each unit." />
      <Stack>
        <Card title="Units" flush><Table caption="Blood units" head={["Unit", "Type", "Where", "Expires", "Status", ""]} rows={units.map((u) => {
          const fits = open.filter((o) => o.blood_unit_id === u.blood_unit_id) as unknown as { value: number; label: string }[];
          return [<strong key="u">{u.unit_number}</strong>, `${u.component}, ${u.abo_group} ${u.rh_factor.toLowerCase()}`, u.facility_name, day(u.expires_at), <Status key="s" value={u.expired && u.status === "Available" ? "Expired" : u.status} />,
            u.status === "Available" && !u.expired && (fits.length ? <FormDialog key="a" small open={<>Give<span className="sr-only"> unit {u.unit_number}</span></>} title={`Give ${u.component.toLowerCase()} ${u.unit_number}`} action={giveBlood} submit="Start transfusion"><Hidden name="unit" value={u.blood_unit_id} /><Select label="Patient" name="visit" required placeholder="Choose a patient" options={fits} /><Select label="Match test" name="match" required defaultValue="Compatible" options={["Compatible", "Emergency release", "Not required"]} /><Select label="Second checker" name="second" required placeholder="Choose a colleague" options={people} hint="Two people check every unit at the bedside." /></FormDialog> : "No matching patient now")];
        })} /></Card>
        <Card title="Transfusions" flush><Table caption="Transfusions" head={["Started", "Patient", "Unit", "Match", "Reaction"]} rows={given.map((g) => [dayTime(g.started_at), `${g.first_name} ${g.last_name}, ${g.mrn}`, `${g.component} ${g.unit_number}`, g.crossmatch_result, g.reaction ?? "None"])} /></Card>
      </Stack></>
  );
}
