import Link from "next/link";
import { notFound } from "next/navigation";
import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { addDays, dayTime, frequency, route, today } from "@/lib/format";
import { conditions, doctors, medications } from "@/lib/options";
import { addDiagnosis, addProcedure, amendNote, changeOrder, closeVisit, orderLab, orderScan, recordVitals, refer, signNote, writeNote } from "@/actions/care";
import { ResultTrend } from "@/components/result-trend";
import { ActionForm, FormDialog } from "@/components/client";
import { MedicationForm } from "@/components/med-forms";
import { Area, Card, Empty, Facts, Hidden, Input, Note, PageHead, Pair, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Visit" };
const none = Promise.resolve([]);

export default async function Visit({ params }: { params: Promise<{ id: string }> }) {
  const me = await staff("view_encounters");
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const v = await one(
    `SELECT e.*, p.first_name, p.last_name, p.mrn, vp.provider_name, d.department_name, r.room_number, b.bed_label
     FROM encounters e JOIN patients p USING (patient_id) LEFT JOIN v_provider vp ON vp.provider_id = e.attending_provider_id LEFT JOIN departments d ON d.department_id = e.department_id
     LEFT JOIN rooms r ON r.room_id = e.room_id LEFT JOIN bed_assignments ba ON ba.encounter_id = e.encounter_id AND ba.released_at IS NULL LEFT JOIN beds b USING (bed_id)
     WHERE e.encounter_id = $1 AND e.deleted_at IS NULL`, [id]);
  if (!v) notFound();
  const { t, lang } = await getT();
  const open = v.status === "Open", can = (p: string) => me.perms.has(p), doctor = me.providerId !== null;
  const [allergies, vitals, notes, dx, procs, orders, rx, labs, scans, referrals, meds, codes, types, tests, scanKinds, cpts, alerts, docs, past] = await Promise.all([
    q("SELECT al.allergen_name FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE patient_id = $1 AND status = 'Active'", [v.patient_id]),
    q("SELECT * FROM vital_signs WHERE encounter_id = $1 ORDER BY recorded_at DESC LIMIT 12", [id]),
    can("view_clinical_notes") ? q("SELECT n.*, nt.note_type_name, v.provider_name, (SELECT count(*) FROM clinical_note_amendments a WHERE a.note_id = n.note_id) AS changes FROM clinical_notes n LEFT JOIN note_types nt USING (note_type_id) LEFT JOIN v_provider v ON v.provider_id = n.provider_id WHERE encounter_id = $1 ORDER BY created_at DESC", [id]) : none,
    can("view_diagnoses") ? q("SELECT d.*, coalesce(d.description, i.description) AS name FROM diagnoses d LEFT JOIN icd10_codes i USING (icd10_code) WHERE encounter_id = $1 ORDER BY diagnosed_datetime", [id]) : none,
    q("SELECT * FROM procedures WHERE encounter_id = $1 ORDER BY procedure_datetime", [id]),
    can("view_medications") ? q("SELECT o.*, m.med_name, m.strength, (SELECT max(administered_at) FROM medication_administrations a WHERE a.med_order_id = o.med_order_id AND a.status = 'Given') AS last FROM medication_orders o JOIN medications m USING (medication_id) WHERE encounter_id = $1 ORDER BY (o.status = 'Active') DESC, start_datetime DESC", [id]) : none,
    can("view_medications") ? q("SELECT p.*, m.med_name, m.strength FROM prescriptions p JOIN medications m USING (medication_id) WHERE encounter_id = $1 ORDER BY prescribed_date DESC", [id]) : none,
    can("view_lab_results") ? q("SELECT o.lab_order_id, o.status, o.order_datetime, t.lab_test_id, t.test_name, t.unit, t.reference_range, r.lab_result_id, r.result_datetime, r.result_value, r.flag FROM lab_orders o JOIN lab_order_items i USING (lab_order_id) JOIN lab_tests t USING (lab_test_id) LEFT JOIN lab_results r ON r.lab_order_id = o.lab_order_id AND r.lab_test_id = i.lab_test_id WHERE encounter_id = $1 ORDER BY order_datetime DESC, test_name", [id]) : none,
    can("view_lab_results") ? q("SELECT o.*, ip.procedure_name, r.impression, r.is_critical FROM imaging_orders o JOIN imaging_procedures ip USING (imaging_procedure_id) LEFT JOIN imaging_studies s USING (imaging_order_id) LEFT JOIN imaging_reports r USING (imaging_study_id) WHERE encounter_id = $1 ORDER BY ordered_at DESC", [id]) : none,
    q("SELECT r.*, v.provider_name FROM referrals r LEFT JOIN v_provider v ON v.provider_id = r.referred_to_provider_id WHERE encounter_id = $1 AND r.deleted_at IS NULL", [id]),
    can("prescribe_medications") && doctor ? medications() : none, can("add_diagnoses") ? conditions() : none,
    can("create_clinical_notes") ? q("SELECT note_type_id AS value, note_type_name AS label FROM note_types ORDER BY 2") : none,
    can("order_labs") ? q("SELECT lab_test_id, test_name FROM lab_tests ORDER BY 2") : none,
    can("order_imaging") ? q("SELECT imaging_procedure_id AS value, procedure_name || CASE WHEN uses_contrast THEN ' (uses contrast)' ELSE '' END AS label FROM imaging_procedures ORDER BY 2") : none,
    can("add_procedures") ? q("SELECT DISTINCT cpt_code || '|' || description AS value, description || ' (' || cpt_code || ')' AS label FROM procedures WHERE cpt_code IS NOT NULL ORDER BY 2") : none,
    can("view_alerts") ? q("SELECT * FROM clinical_alerts WHERE patient_id = $1 AND status = 'Open'", [v.patient_id]) : none,
    doctor ? doctors() : none,
    can("view_lab_results") ? q("SELECT r.*, t.unit FROM lab_results r JOIN lab_tests t USING (lab_test_id) JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) WHERE e.patient_id = $1", [v.patient_id]) : none,
  ]);
  const allergyNames = allergies.map((a) => a.allergen_name as string), visit = <Hidden name="visit" value={id} />, name = `${v.first_name} ${v.last_name}`;
  return (
    <>
      <PageHead title={<>{v.encounter_type} visit, <Link className="link" href={`/staff/patients/${v.patient_id}`}>{name}</Link></>} sub={`${v.mrn}. Started ${dayTime(v.admit_datetime)}`}>
        <Link className="btn btn-plain" href={`/staff/visits/${id}/summary`}>Printable summary</Link>
        {open && can("close_encounters") && doctor && <FormDialog open="Finish visit" title={`Finish the visit of ${name}`} action={closeVisit} submit="Finish visit" intro="This frees the bed, stops hospital medication orders and gives the patient a summary.">
          {visit}<Select label="Going to" name="to" required defaultValue="Home" options={["Home", "Home with care", "Rehabilitation", "Another hospital", "Left against advice"]} /><Input label="Main diagnosis" name="diagnosis" maxLength={255} defaultValue={dx.at(-1)?.name ?? ""} /><Area label="What to do at home" name="instructions" required hint="The patient reads this. Use plain words." /><Pair><Input label="Follow-up date" name="followup" type="date" min={today()} defaultValue={addDays(today(), 14)} /><span /></Pair><Area label="When to call us" name="precautions" rows={2} />
        </FormDialog>}
      </PageHead>
      <Stack>
        {allergyNames.length > 0 && <Note tone="bad"><strong>Allergies: {allergyNames.join(", ")}</strong></Note>}
        {alerts.length > 0 && <Note tone="warn"><strong>{alerts.length === 1 ? "1 open safety alert." : `${alerts.length} open safety alerts.`}</strong> {alerts[0].message} <Link className="link" href="/staff/alerts">Review alerts</Link></Note>}
        <Card><Facts cols={3} items={[["Status", <Status key="s" value={v.status} />], ["Doctor", v.provider_name], ["Department", v.department_name], ["Room and bed", [v.room_number && `Room ${v.room_number}`, v.bed_label && `bed ${v.bed_label}`].filter(Boolean).join(", ") || "None"], ["Ended", v.discharge_datetime ? dayTime(v.discharge_datetime) : "Still open"], ["Went to", v.discharge_disposition]]} /></Card>

        <Card title="Vital signs" flush action={open && can("record_vitals") && <FormDialog small tone="primary" open="Record" title="Record vital signs" action={recordVitals} submit="Save">
          {visit}<Pair><Input label="Upper blood pressure" name="sys" type="number" inputMode="numeric" /><Input label="Lower blood pressure" name="dia" type="number" inputMode="numeric" /></Pair><Pair><Input label="Heart rate (bpm)" name="hr" type="number" /><Input label="Breaths per minute" name="rr" type="number" /></Pair><Pair><Input label="Temperature (°C)" name="temp" type="number" step="0.1" /><Input label="Oxygen (%)" name="spo2" type="number" step="0.1" /></Pair><Pair><Input label="Weight (kg)" name="weight" type="number" step="0.1" /><Input label="Height (cm)" name="height" type="number" step="0.1" /></Pair>
        </FormDialog>}><Table caption="Vital signs" head={["When", "Blood pressure", "Heart", "Breathing", "Temperature", "Oxygen", "Weight"]} rows={vitals.map((x) => [dayTime(x.recorded_at), x.systolic_bp && `${x.systolic_bp}/${x.diastolic_bp}`, x.heart_rate, x.respiratory_rate, x.temperature && `${x.temperature} °C`, x.oxygen_saturation && `${x.oxygen_saturation}%`, x.weight_kg && `${x.weight_kg} kg`])} /></Card>

        {can("view_medications") && <Card title="Medications" flush action={meds.length > 0 && <>{open && <MedicationForm kind="hospital" visit={Number(id)} meds={meds as never} allergies={allergyNames} />}<MedicationForm kind="home" visit={Number(id)} meds={meds as never} allergies={allergyNames} /></>}>
          <h3 className="px-4 pt-4 font-semibold">During this stay</h3>
          <Table caption="Hospital medication orders" head={["Medication", "Dose", "Last given", "Status", ""]} empty="No orders." rows={orders.map((o) => [<strong key="m">{o.med_name} {o.strength}</strong>, `${o.dose} ${route(o.route)}, ${frequency(o.frequency)}`, o.last ? dayTime(o.last) : "Not yet", <Status key="s" value={o.status} label={o.status === "OnHold" ? "On hold" : undefined} />,
            meds.length > 0 && ["Active", "OnHold"].includes(o.status) && <div key="a" className="flex flex-wrap gap-2"><ActionForm inline tone="plain" action={changeOrder} submit={o.status === "Active" ? "Hold" : "Resume"}><Hidden name="id" value={o.med_order_id} /><Hidden name="to" value={o.status === "Active" ? "OnHold" : "Active"} /></ActionForm><ActionForm inline tone="plain" action={changeOrder} submit="Stop" confirm="Stop it?"><Hidden name="id" value={o.med_order_id} /><Hidden name="to" value="Stopped" /></ActionForm></div>])} />
          <h3 className="border-t border-line px-4 pt-4 font-semibold">Prescribed for home</h3>
          <Table caption="Prescriptions" head={["Medication", "How to take it", "Quantity", "Status"]} empty="No prescriptions." rows={rx.map((r) => [<strong key="m">{r.med_name} {r.strength}</strong>, `${r.dose} ${route(r.route)}, ${frequency(r.frequency)}`, r.quantity, <Status key="s" value={r.status} />])} /></Card>}

        {can("view_diagnoses") && <Card title="Diagnoses and procedures" flush action={<>{can("add_diagnoses") && <FormDialog small open="Add diagnosis" title="Add a diagnosis" action={addDiagnosis} submit="Add">{visit}<Select label="Diagnosis" name="code" required placeholder="Choose" options={codes as never} /><Select label="Type" name="type" required defaultValue="Working" options={["Admitting", "Working", "Final", "Discharge"]} /></FormDialog>}
          {open && can("add_procedures") && <FormDialog small open="Add procedure" title="Add a procedure" action={addProcedure} submit="Add">{visit}<Select label="Procedure" name="procedure" required placeholder="Choose" options={cpts as never} /></FormDialog>}
          {open && doctor && can("prescribe_medications") && <FormDialog small open="Refer" title="Refer to a colleague" action={refer} submit="Send referral">{visit}<Select label="Refer to" name="to" required placeholder="Choose" options={(docs as { value: number; label: string }[]).filter((d) => d.value !== me.providerId)} /><Select label="How soon" name="priority" required defaultValue="Routine" options={["Routine", "Urgent", "STAT"]} /><Area label="Reason" name="reason" required /></FormDialog>}</>}>
          <Table caption="Diagnoses, procedures and referrals" head={["What", "Kind", "When"]} empty="Nothing recorded." rows={[...dx.map((d) => [<><strong>{d.name}</strong> <span className="text-muted">{d.icd10_code}</span></>, `${d.diagnosis_type ?? ""} diagnosis`, dayTime(d.diagnosed_datetime)]), ...procs.map((x) => [<strong key="p">{x.description}</strong>, "Procedure", dayTime(x.procedure_datetime)]), ...referrals.map((r) => [<><strong>{r.provider_name ?? r.referred_to_organization}</strong> {r.reason}</>, `Referral, ${r.status.toLowerCase()}`, dayTime(r.referral_date)])]} /></Card>}

        {can("view_lab_results") && <Card title="Labs and scans" flush action={<>{open && doctor && can("order_labs") && <FormDialog small open="Order labs" title="Order lab tests" action={orderLab} submit="Order">{visit}<fieldset><legend className="label">Tests</legend><div className="grid gap-x-4 sm:grid-cols-2">{tests.map((x) => <label key={x.lab_test_id} className="flex min-h-11 items-center gap-2"><input type="checkbox" name="tests" value={x.lab_test_id} className="size-5" />{x.test_name}</label>)}</div></fieldset></FormDialog>}
          {open && doctor && can("order_imaging") && <FormDialog small open="Order scan" title="Order a scan" action={orderScan} submit="Order">{visit}<Select label="Scan" name="scan" required placeholder="Choose" options={scanKinds as never} /><Select label="How soon" name="priority" required defaultValue="Routine" options={["Routine", "Urgent", "STAT"]} /><Input label="Reason" name="reason" required maxLength={255} /></FormDialog>}</>}>
          <Table caption="Labs and scans" head={["Test", "Result", "Usual range", "Status"]} empty="Nothing ordered." rows={[...labs.map((l) => [<>{l.result_value ? <ResultTrend row={l} all={past} t={t} lang={lang} /> : <strong>{l.test_name}</strong>} <span className="block text-sm text-muted">{dayTime(l.order_datetime)}</span></>, l.result_value ? `${l.result_value} ${l.unit ?? ""}` : "Waiting", l.reference_range, <Status key="s" value={l.flag ?? l.status} />]), ...scans.map((s) => [<><strong>{s.procedure_name}</strong> <span className="block text-sm text-muted">{dayTime(s.ordered_at)}</span></>, s.impression ?? "Waiting", "", <Status key="s" value={s.is_critical ? "Severe" : s.status} label={s.is_critical ? "Critical" : undefined} />])]} /></Card>}

        {can("view_clinical_notes") && <Card title="Notes" action={can("create_clinical_notes") && <FormDialog small tone="primary" open="Write a note" title="Write a note" action={writeNote} submit="Save">{visit}<Pair><Select label="Kind of note" name="type" required placeholder="Choose" options={types as never} /><Input label="Title" name="title" maxLength={150} /></Pair><Area label="Note" name="text" required rows={8} />{doctor ? <label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="sign" className="size-5" />Sign it now</label> : <Note>Your note goes to the visit&apos;s doctor, who signs it.</Note>}</FormDialog>}>
          {notes.length ? <ul className="grid gap-5">{notes.map((n) => <li key={n.note_id}>
            <div className="flex flex-wrap items-center gap-2"><strong>{n.note_title ?? n.note_type_name}</strong><Status value={n.note_status} />{n.changes > 0 && <span className="text-sm text-muted">Changed {n.changes} {n.changes === 1 ? "time" : "times"}</span>}</div>
            <p className="text-sm text-muted">{n.provider_name}, {dayTime(n.created_at)}</p><p className="mt-1 max-w-prose whitespace-pre-line">{n.note_text}</p>
            {n.provider_id === me.providerId && <div className="no-print mt-2 flex flex-wrap gap-2">{n.note_status === "Draft" && can("sign_clinical_notes") && <ActionForm inline action={signNote} submit="Sign"><Hidden name="id" value={n.note_id} /></ActionForm>}{can("edit_clinical_notes") && <FormDialog small open="Change" title="Change this note" action={amendNote} submit="Save change"><Hidden name="id" value={n.note_id} /><Area label="Note" name="text" required rows={8} defaultValue={n.note_text} />{n.note_status !== "Draft" && <Input label="Reason for the change" name="reason" required maxLength={255} />}</FormDialog>}</div>}
          </li>)}</ul> : <Empty>No notes yet.</Empty>}</Card>}
      </Stack>
    </>
  );
}
