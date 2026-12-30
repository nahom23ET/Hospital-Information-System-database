import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime, everyHours, frequency, route } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { coworkers } from "@/lib/options";
import { recordDose } from "@/actions/care";
import { FormDialog } from "@/components/client";
import { Badge, Card, Empty, Hidden, Input, Note, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Give medications" };
export default async function Doses() {
  const me = await staff("administer_medications");
  const { t } = await getT();
  const [orders, recent, people] = await Promise.all([
    q(`SELECT o.*, m.med_name, m.strength, m.requires_witness, p.patient_id, p.first_name, p.last_name, p.mrn, p.dob, r.room_number, b.bed_label,
         (SELECT extract(epoch FROM localtimestamp - max(administered_at)) / 3600 FROM medication_administrations a WHERE a.med_order_id = o.med_order_id AND a.status = 'Given')::float AS hours,
         (SELECT max(administered_at) FROM medication_administrations a WHERE a.med_order_id = o.med_order_id AND a.status = 'Given') AS last,
         (SELECT message FROM clinical_alerts c WHERE c.med_order_id = o.med_order_id AND c.status = 'Open' AND c.severity IN ('Contraindicated', 'Major') LIMIT 1) AS blocked,
         (SELECT string_agg(al.allergen_name, ', ') FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE pa.patient_id = p.patient_id AND pa.status = 'Active') AS allergies
       FROM medication_orders o JOIN medications m USING (medication_id) JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) LEFT JOIN rooms r ON r.room_id = e.room_id
       LEFT JOIN bed_assignments ba ON ba.encounter_id = e.encounter_id AND ba.released_at IS NULL LEFT JOIN beds b USING (bed_id)
       WHERE o.status = 'Active' AND e.status = 'Open' AND e.deleted_at IS NULL AND (o.end_datetime IS NULL OR o.end_datetime > localtimestamp) AND o.start_datetime <= localtimestamp ORDER BY r.room_number NULLS LAST, b.bed_label, p.last_name, m.med_name`),
    q("SELECT a.*, m.med_name, m.strength, p.first_name, p.last_name, e.first_name || ' ' || e.last_name AS by FROM medication_administrations a JOIN medication_orders o USING (med_order_id) JOIN medications m USING (medication_id) JOIN encounters v USING (encounter_id) JOIN patients p USING (patient_id) LEFT JOIN employees e ON e.employee_id = a.administered_by_employee_id ORDER BY a.recorded_at DESC LIMIT 15"),
    coworkers(me.employeeId),
  ]);
  const groups = new Map<number, typeof orders>();
  for (const o of orders) groups.set(o.patient_id, [...(groups.get(o.patient_id) ?? []), o]);
  const state = (o: (typeof orders)[number]) => {
    if (o.blocked) return <Badge tone="bad">Stopped by an alert</Badge>;
    const every = everyHours(o.frequency);
    if (every === null) return <Badge>If needed</Badge>;
    if (o.hours === null) return <Badge tone="warn">First dose due</Badge>;
    return o.hours >= every ? <Badge tone="warn">Due now</Badge> : <Badge tone="good">Next in {Math.max(1, Math.round(every - o.hours))} h</Badge>;
  };
  return (
    <>
      <PageHead title={t("Give medications")} sub="Check the name and the record number with the patient before each dose." />
      <Stack>
        {!groups.size && <Card><Empty>No patients in hospital have active medication orders.</Empty></Card>}
        {[...groups.values()].map((list) => <Card key={list[0].patient_id} title={<>{list[0].first_name} {list[0].last_name} <span className="font-normal text-muted">{list[0].mrn}{list[0].room_number && `, room ${list[0].room_number}`}{list[0].bed_label && `, bed ${list[0].bed_label}`}</span></>}>
          {list[0].allergies && <div className="mb-3"><Note tone="bad"><strong>Allergies: {list[0].allergies}</strong></Note></div>}
          <ul className="divide-y divide-line">{list.map((o) => <li key={o.med_order_id} className="flex flex-wrap items-center justify-between gap-3 py-3">
            <div className="min-w-0"><strong>{o.med_name} {o.strength}</strong> {state(o)}<span className="block">{o.dose} {route(o.route)}, {frequency(o.frequency)}</span><span className="block text-sm text-muted">{o.last ? `Last given ${dayTime(o.last)}` : "Not given yet"}</span>{o.blocked && <span className="block max-w-prose font-semibold text-bad">{o.blocked} A doctor must decide first.</span>}</div>
            <FormDialog small tone={o.blocked ? "plain" : "primary"} open={<>Record<span className="sr-only"> {o.med_name} for {o.first_name} {o.last_name}</span></>} title={`${o.med_name}, ${o.first_name} ${o.last_name}`} action={recordDose} submit="Save">
              <Hidden name="order" value={o.med_order_id} />
              <Note>{o.dose} {route(o.route)}. {o.mrn}.</Note>
              <Select label="What happened" name="status" required defaultValue={o.blocked ? "Held" : "Given"} options={[...(o.blocked ? [] : ["Given"]), "Held", "Refused", "Missed"]} />
              {o.requires_witness && <Select label="Second checker" name="witness" required={!o.blocked} placeholder="Choose a colleague" options={people} hint="This medication needs two people." />}
              <Input label="Reason or note" name="reason" maxLength={255} hint="Needed when the dose was not given." />
            </FormDialog>
          </li>)}</ul>
        </Card>)}
        <Card title="Latest records" flush><Table caption="Latest records" head={["When", "Patient", "Medication", "Result", "By"]} rows={recent.map((a) => [dayTime(a.administered_at ?? a.scheduled_at), `${a.first_name} ${a.last_name}`, `${a.med_name} ${a.strength ?? ""}, ${a.dose_given ?? ""}`, <><Status value={a.status} /> {a.reason}</>, a.by])} /></Card>
      </Stack>
    </>
  );
}
