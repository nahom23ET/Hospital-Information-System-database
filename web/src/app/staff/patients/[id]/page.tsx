import Link from "next/link";
import { notFound } from "next/navigation";
import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { age, day, dayTime, frequency, route, today } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { trends } from "@/lib/chart-data";
import { conditions, departments, doctors, type Search } from "@/lib/options";
import { addAllergy, addProblem, admit, endAllergy, endPrescription, updatePatient } from "@/actions/care";
import { grantAccess, removeAccess } from "@/actions/hospital";
import { ActionForm, FormDialog } from "@/components/client";
import { LineChart } from "@/components/charts";
import { ResultTrend } from "@/components/result-trend";
import { Card, Empty, Facts, Hidden, Input, Note, PageHead, Pair, Select, Stack, Status, Table, Tabs } from "@/components/ui";

export const metadata = { title: "Patient chart" };
const nullIf = (ok: boolean, sql: string, id: string) => (ok ? q(sql, [id]) : Promise.resolve([]));

export default async function Chart({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Search }) {
  const me = await staff("view_patients");
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const can = (p: string) => me.perms.has(p);
  const p = await one("SELECT p.*, b.abo_group, b.rh_factor FROM patients p LEFT JOIN patient_blood_types b USING (patient_id) WHERE patient_id = $1 AND deleted_at IS NULL", [id]);
  if (!p) notFound();
  const clinical = can("view_encounters") || can("view_medications") || can("view_lab_results");
  const tabs = [{ key: "summary", label: "Summary", ok: true }, { key: "visits", label: "Visits", ok: can("view_encounters") }, { key: "meds", label: "Medications", ok: can("view_medications") }, { key: "results", label: "Results", ok: can("view_lab_results") }, { key: "notes", label: "Notes", ok: can("view_clinical_notes") }, { key: "history", label: "History", ok: clinical }].filter((x) => x.ok);
  const asked = (await searchParams).tab;
  const tab = tabs.find((x) => x.key === asked)?.key ?? "summary";
  // Every look at a chart is recorded. Repeat looks within ten minutes count once per section.
  await q("INSERT INTO chart_access_logs (user_id, patient_id, accessed_at, section_viewed) SELECT $1, $2, localtimestamp, $3::varchar WHERE NOT EXISTS (SELECT 1 FROM chart_access_logs WHERE user_id = $1 AND patient_id = $2 AND section_viewed = $3::varchar AND accessed_at > localtimestamp - interval '10 minutes')", [me.userId, id, tabs.find((x) => x.key === tab)!.label]);
  const [allergies, open] = await Promise.all([
    q("SELECT pa.patient_allergy_id, al.allergen_name, pa.reaction, pa.severity FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE patient_id = $1 AND status = 'Active'", [id]),
    one("SELECT encounter_id, encounter_type FROM encounters WHERE patient_id = $1 AND status = 'Open' AND deleted_at IS NULL ORDER BY admit_datetime DESC LIMIT 1", [id]),
  ]);
  const name = `${p.first_name} ${p.last_name}`;
  return (
    <>
      <PageHead title={<>{name}{p.preferred_name && p.preferred_name !== p.first_name && <span className="font-normal text-muted"> ({p.preferred_name})</span>}</>} sub={`${p.mrn}. Born ${day(p.dob)} (${age(p.dob)} years). ${{ F: "Female", M: "Male" }[p.sex as string] ?? p.sex ?? ""}${p.pronouns ? `, ${p.pronouns}` : ""}`}>
        {open && can("view_encounters") && <Link className="btn btn-primary" href={`/staff/visits/${open.encounter_id}`}>Go to open {open.encounter_type} visit</Link>}
        {!open && can("create_encounters") && <FormDialog open="Start a visit" title={`Start a visit for ${name}`} action={admit} submit="Start visit" tone="primary">
          <Hidden name="patient" value={id} /><Select label="Type of visit" name="type" required defaultValue="Outpatient" options={["Outpatient", "Inpatient", "ER"]} /><Select label="Department" name="department" required placeholder="Choose a department" options={await departments()} /><Select label="Doctor" name="provider" required placeholder="Choose a doctor" defaultValue={me.providerId ?? ""} options={await doctors()} />
        </FormDialog>}
        {can("create_appointments") && <Link className="btn btn-plain" href={`/staff/appointments/new?patient=${id}`}>Book appointment</Link>}
        {can("edit_patients") && <FormDialog open="Edit details" title="Edit details" action={updatePatient} submit="Save"><Hidden name="patient" value={id} /><Pair><Input label="First name" name="first" required defaultValue={p.first_name} /><Input label="Last name" name="last" required defaultValue={p.last_name} /></Pair><Pair><Input label="Preferred name" name="preferred" defaultValue={p.preferred_name ?? ""} /><Input label="Pronouns" name="pronouns" defaultValue={p.pronouns ?? ""} /></Pair><Input label="Phone" name="phone" type="tel" defaultValue={p.phone ?? ""} /></FormDialog>}
      </PageHead>
      <div className="mb-5"><Note tone={allergies.length ? "bad" : "good"}><strong>{allergies.length ? `Allergies: ${allergies.map((a) => a.allergen_name).join(", ")}` : "No known allergies"}</strong></Note></div>
      <Tabs label="Chart sections" current={tab} items={tabs.map((x) => ({ ...x, href: `?tab=${x.key}` }))} />
      {tab === "summary" && <Summary id={id} p={p} me={me} allergies={allergies} />}
      {tab === "visits" && <Visits id={id} />}
      {tab === "meds" && <Meds id={id} edit={can("prescribe_medications")} open={open?.encounter_id} />}
      {tab === "results" && <Results id={id} genes={can("view_genetic_results")} />}
      {tab === "notes" && <Notes id={id} />}
      {tab === "history" && <History id={id} />}
    </>
  );
}

async function Summary({ id, p, me, allergies }: { id: string; p: Awaited<ReturnType<typeof q>>[number]; me: Awaited<ReturnType<typeof staff>>; allergies: Awaited<ReturnType<typeof q>> }) {
  const can = (x: string) => me.perms.has(x);
  const [access, problems, vitals, cover, contacts, appts, team, allergens, codes] = await Promise.all([
    q("SELECT * FROM v_live_proxy WHERE patient_id = $1 ORDER BY granted_at", [id]),
    nullIf(can("view_diagnoses"), "SELECT * FROM patient_problems WHERE patient_id = $1 ORDER BY status, onset_date DESC NULLS LAST", id),
    nullIf(can("view_encounters"), "SELECT v.* FROM vital_signs v LEFT JOIN encounters e USING (encounter_id) LEFT JOIN check_ins c ON c.checkin_id = v.checkin_id WHERE coalesce(e.patient_id, c.patient_id) = $1 ORDER BY recorded_at DESC LIMIT 10", id),
    q("SELECT pi.policy_number, i.payer_name, i.plan_name, pi.is_primary FROM patient_insurance pi JOIN insurance_plans i USING (insurance_id) WHERE patient_id = $1 AND pi.deleted_at IS NULL AND coalesce(expiration_date, current_date) >= current_date ORDER BY is_primary DESC", [id]),
    q("SELECT * FROM patient_emergency_contacts WHERE patient_id = $1 ORDER BY is_primary DESC", [id]),
    nullIf(can("view_appointments"), "SELECT a.*, v.provider_name FROM appointments a JOIN v_provider v USING (provider_id) WHERE patient_id = $1 AND a.status = 'Scheduled' AND appt_datetime > localtimestamp ORDER BY appt_datetime LIMIT 5", id),
    q("SELECT ct.care_role, e.first_name || ' ' || e.last_name AS name FROM patient_care_team ct JOIN employees e USING (employee_id) WHERE patient_id = $1 AND ct.end_date IS NULL", [id]),
    can("create_clinical_notes") ? q("SELECT allergy_id AS value, allergen_name AS label FROM allergies ORDER BY 2") : [],
    can("add_diagnoses") ? conditions() : [],
  ]);
  const v = vitals[0], bp = vitals.filter((x) => x.systolic_bp).reverse();
  return (
    <div className="grid items-start gap-5 lg:grid-cols-2">
      {can("view_diagnoses") && <Card title="Conditions" flush action={can("add_diagnoses") && <FormDialog small open="Add" title="Add a condition" action={addProblem} submit="Add"><Hidden name="patient" value={id} /><Select label="Condition" name="code" required placeholder="Choose" options={codes} /><Input label="Since" name="since" type="date" max={today()} /></FormDialog>}>
        <Table caption="Conditions" head={["Condition", "Since", "Status"]} empty="No conditions recorded." rows={problems.map((x) => [<strong key="n">{x.problem_name}</strong>, day(x.onset_date), <Status key="s" value={x.status} />])} /></Card>}
      <Card title="Allergies" flush action={can("create_clinical_notes") && <FormDialog small open="Add" title="Add an allergy" action={addAllergy} submit="Add"><Hidden name="patient" value={id} /><Select label="Allergy" name="allergy" required placeholder="Choose" options={allergens as never} /><Input label="What happens" name="reaction" maxLength={255} placeholder="Rash" /><Select label="How serious" name="severity" required placeholder="Choose" options={["Mild", "Moderate", "Severe"]} /></FormDialog>}>
        <Table caption="Allergies" head={["Allergy", "Reaction", "Severity", ""]} empty="No known allergies." rows={allergies.map((a) => [<strong key="n">{a.allergen_name}</strong>, a.reaction, <Status key="s" value={a.severity} />, can("create_clinical_notes") && <ActionForm key="e" inline tone="plain" action={endAllergy} submit="Remove" confirm="Remove it?"><Hidden name="id" value={a.patient_allergy_id} /></ActionForm>])} /></Card>
      {v && <Card title={`Latest vital signs, ${dayTime(v.recorded_at)}`}><Facts cols={3} items={[["Blood pressure", v.systolic_bp && `${v.systolic_bp}/${v.diastolic_bp}`], ["Heart rate", v.heart_rate && `${v.heart_rate} bpm`], ["Temperature", v.temperature && `${v.temperature} °C`], ["Oxygen", v.oxygen_saturation && `${v.oxygen_saturation}%`], ["Breathing rate", v.respiratory_rate], ["Weight", v.weight_kg && `${v.weight_kg} kg`]]} />
        {bp.length > 1 && <div className="mt-5"><LineChart title="Blood pressure" unit="mmHg" series={[{ name: "Upper", points: bp.map((x) => ({ x: dayTime(x.recorded_at), y: Number(x.systolic_bp) })) }, { name: "Lower", points: bp.map((x) => ({ x: dayTime(x.recorded_at), y: Number(x.diastolic_bp) })) }]} /></div>}</Card>}
      <Card title="Contact and cover"><Facts items={[["Phone", p.phone], ["Language", p.preferred_language], ["Blood type", p.abo_group && `${p.abo_group} ${p.rh_factor.toLowerCase()}`], ["Insurance", cover.map((c) => [c.payer_name, c.plan_name].filter(Boolean).join(" ")).join(", ") || "None"], ["Emergency contact", contacts.map((c) => `${c.contact_name} (${c.relationship_to_patient}), ${c.phone}`).join("; ")], ["Care team", team.map((c) => `${c.name}, ${c.care_role}`).join("; ")]]} /></Card>
      <Card title="Caregivers who can see this record" flush action={can("edit_patients") && <FormDialog small open="Add" title="Give a caregiver access" action={grantAccess} submit="Give access" intro={<Note>They see everything in this record through their own patient portal. A parent's access stops on the 18th birthday.</Note>}><Hidden name="patient" value={id} /><Input label="Their portal username" name="username" required maxLength={100} placeholder="first.last" /><Select label="Relationship" name="relationship" required placeholder="Choose" options={["Parent", "Legal guardian", "Spouse or partner", "Adult child", "Other caregiver"]} /><label className="flex items-start gap-3"><input type="checkbox" name="checked" className="mt-1 size-5" />I checked their ID, and the patient agreed or the law allows it.</label></FormDialog>}>
        <Table caption="Caregivers" head={["Name", "Relationship", "Since", ""]} empty="Nobody else can see this record." rows={access.map((x) => [<strong key="n">{x.caregiver_name}</strong>, x.relationship, day(x.granted_at), can("edit_patients") && <ActionForm key="e" inline tone="bad" action={removeAccess} submit="Remove" confirm="Remove access?"><Hidden name="id" value={x.proxy_id} /></ActionForm>])} /></Card>
      {can("view_appointments") && <Card title="Coming appointments" flush><Table caption="Coming appointments" head={["When", "Doctor"]} empty="Nothing booked." rows={appts.map((a) => [dayTime(a.appt_datetime), a.provider_name])} /></Card>}
    </div>
  );
}

async function Visits({ id }: { id: string }) {
  const rows = await q("SELECT e.*, v.provider_name, d.department_name, (SELECT string_agg(DISTINCT x.description, ', ') FROM diagnoses x WHERE x.encounter_id = e.encounter_id) AS dx FROM encounters e LEFT JOIN v_provider v ON v.provider_id = e.attending_provider_id LEFT JOIN departments d ON d.department_id = e.department_id WHERE patient_id = $1 AND e.deleted_at IS NULL ORDER BY admit_datetime DESC", [id]);
  return <Card flush><Table caption="Visits" head={["Started", "Type", "Where", "Doctor", "Diagnosis", "Status", ""]} rows={rows.map((e) => [dayTime(e.admit_datetime), e.encounter_type, e.department_name, e.provider_name, e.dx, <Status key="s" value={e.status} />, <Link key="l" className="link" href={`/staff/visits/${e.encounter_id}`}>Open<span className="sr-only"> visit from {day(e.admit_datetime)}</span></Link>])} /></Card>;
}

async function Meds({ id, edit, open }: { id: string; edit: boolean; open?: number }) {
  const [rx, orders, home] = await Promise.all([
    q("SELECT p.*, m.med_name, m.strength, v.provider_name FROM prescriptions p JOIN medications m USING (medication_id) LEFT JOIN v_provider v USING (provider_id) WHERE patient_id = $1 ORDER BY (p.status = 'Active') DESC, prescribed_date DESC", [id]),
    q("SELECT o.*, m.med_name, m.strength FROM medication_orders o JOIN medications m USING (medication_id) JOIN encounters e USING (encounter_id) WHERE e.patient_id = $1 ORDER BY (o.status = 'Active') DESC, start_datetime DESC", [id]),
    q("SELECT h.*, m.med_name, m.strength FROM patient_home_medications h JOIN medications m USING (medication_id) WHERE patient_id = $1 ORDER BY stopped_on NULLS FIRST", [id]),
  ]);
  return (
    <Stack>
      {edit && <Note>{open ? <>To prescribe or order, go to the <Link className="link" href={`/staff/visits/${open}`}>open visit</Link>.</> : "To prescribe, start a visit first."}</Note>}
      <Card title="Prescriptions" flush><Table caption="Prescriptions" head={["Medication", "How to take it", "From", "Status", ""]} rows={rx.map((r) => [<strong key="m">{r.med_name} {r.strength}</strong>, `${r.dose} ${route(r.route)}, ${frequency(r.frequency)}. ${r.refills ?? 0} refills`, `${day(r.start_date ?? r.prescribed_date)}, ${r.provider_name ?? ""}`, <Status key="s" value={r.status} />, edit && r.status === "Active" && <ActionForm key="e" inline tone="plain" action={endPrescription} submit="Stop" confirm="Stop it?"><Hidden name="id" value={r.prescription_id} /></ActionForm>])} /></Card>
      <Card title="Hospital orders" flush><Table caption="Hospital orders" head={["Medication", "Dose", "Started", "Status"]} rows={orders.map((o) => [<strong key="m">{o.med_name} {o.strength}</strong>, `${o.dose} ${route(o.route)}, ${frequency(o.frequency)}`, dayTime(o.start_datetime), <Status key="s" value={o.status} />])} /></Card>
      <Card title="Taken at home" flush><Table caption="Taken at home" head={["Medication", "Dose", "Since", "Told by"]} rows={home.map((h) => [<strong key="m">{h.med_name} {h.strength}</strong>, `${h.dose ?? ""} ${frequency(h.frequency)}`, h.stopped_on ? `Stopped ${day(h.stopped_on)}` : day(h.started_on), h.information_source])} /></Card>
    </Stack>
  );
}

async function Results({ id, genes }: { id: string; genes: boolean }) {
  const [labs, scans, gene] = await Promise.all([
    q("SELECT r.*, t.test_name, t.unit, t.reference_range FROM lab_results r JOIN lab_tests t USING (lab_test_id) JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) WHERE e.patient_id = $1 ORDER BY result_datetime DESC, test_name LIMIT 200", [id]),
    q("SELECT o.imaging_order_id, o.status, o.ordered_at, ip.procedure_name, r.findings, r.impression, r.is_critical, r.status AS report FROM imaging_orders o JOIN imaging_procedures ip USING (imaging_procedure_id) JOIN encounters e USING (encounter_id) LEFT JOIN imaging_studies s USING (imaging_order_id) LEFT JOIN imaging_reports r USING (imaging_study_id) WHERE e.patient_id = $1 ORDER BY ordered_at DESC", [id]),
    nullIf(genes, "SELECT * FROM patient_genetic_results WHERE patient_id = $1", id),
  ]);
  const lines = trends(labs, "en");
  const { t, lang } = await getT();
  return (
    <Stack>
      {lines.length > 0 && <div className="grid gap-5 lg:grid-cols-2">{lines.map((l) => <Card key={l.name}><LineChart title={l.name} unit={l.unit} band={l.band} series={[{ name: l.name, points: l.points }]} /></Card>)}</div>}
      <Card title="Lab results" flush><Table caption="Lab results" head={["When", "Test", "Result", "Usual range", "Flag"]} rows={labs.map((l) => [dayTime(l.result_datetime), <ResultTrend key="t" row={l} all={labs} t={t} lang={lang} />, <strong key="r" className="num">{l.result_value} {l.unit}</strong>, l.reference_range, <Status key="f" value={l.flag} />])} /></Card>
      <Card title="Scans">{scans.length ? <ul className="grid gap-4">{scans.map((s) => <li key={s.imaging_order_id}><div className="flex flex-wrap items-center gap-2"><strong>{s.procedure_name}</strong><Status value={s.is_critical ? "Severe" : s.status} label={s.is_critical ? "Critical" : undefined} /><span className="text-muted">{day(s.ordered_at)}</span></div>{s.impression && <p className="mt-1 max-w-prose"><strong>Conclusion:</strong> {s.impression}</p>}{s.findings && <p className="max-w-prose text-muted">{s.findings}</p>}</li>)}</ul> : <Empty>No scans.</Empty>}</Card>
      {genes && gene.length > 0 && <Card title="Genetic results" flush><Table caption="Genetic results" head={["Gene", "Type", "Meaning", "Reported"]} rows={gene.map((g) => [g.gene, g.genotype, g.phenotype, day(g.reported_on)])} /></Card>}
    </Stack>
  );
}

async function Notes({ id }: { id: string }) {
  const rows = await q("SELECT n.*, nt.note_type_name, v.provider_name FROM clinical_notes n JOIN encounters e USING (encounter_id) LEFT JOIN note_types nt USING (note_type_id) LEFT JOIN v_provider v ON v.provider_id = n.provider_id WHERE e.patient_id = $1 ORDER BY n.created_at DESC", [id]);
  if (!rows.length) return <Card><Empty>No notes yet.</Empty></Card>;
  return <Stack>{rows.map((n) => <Card key={n.note_id} title={n.note_title ?? n.note_type_name} action={<Status value={n.note_status} />}><p className="mb-2 text-sm text-muted">{n.note_type_name}. {n.provider_name}, {dayTime(n.created_at)}. <Link className="link" href={`/staff/visits/${n.encounter_id}`}>Open visit</Link></p><p className="max-w-prose whitespace-pre-line">{n.note_text}</p></Card>)}</Stack>;
}

async function History({ id }: { id: string }) {
  const [shots, family, social, devices, surgeries, goals] = await Promise.all([
    q("SELECT i.*, v.vaccine_name FROM patient_immunizations i JOIN vaccines v USING (vaccine_id) WHERE patient_id = $1 ORDER BY administered_on DESC", [id]),
    q("SELECT * FROM patient_family_history WHERE patient_id = $1", [id]),
    one("SELECT * FROM patient_social_history WHERE patient_id = $1 ORDER BY recorded_on DESC LIMIT 1", [id]),
    q("SELECT * FROM patient_devices WHERE patient_id = $1", [id]),
    q("SELECT s.*, v.provider_name FROM surgical_cases s JOIN encounters e USING (encounter_id) LEFT JOIN v_provider v ON v.provider_id = s.primary_surgeon_id WHERE e.patient_id = $1 ORDER BY scheduled_start DESC", [id]),
    q("SELECT * FROM patient_goals WHERE patient_id = $1", [id]),
  ]);
  const need = (v: unknown) => (v ? "Yes" : "No");
  return (
    <div className="grid items-start gap-5 lg:grid-cols-2">
      <Card title="Vaccines" flush><Table caption="Vaccines" head={["Vaccine", "Date", "Dose"]} rows={shots.map((s) => [s.vaccine_name, day(s.administered_on), s.dose_number])} /></Card>
      <Card title="Family" flush><Table caption="Family history" head={["Relative", "Condition", "Age"]} rows={family.map((f) => [f.relationship, f.condition_name, f.age_at_onset])} /></Card>
      <Card title="Surgeries" flush><Table caption="Surgeries" head={["Surgery", "When", "Surgeon", "Status"]} rows={surgeries.map((s) => [s.procedure_name, day(s.scheduled_start), s.provider_name, <Status key="s" value={s.status} />])} /></Card>
      <Card title="Implants and devices" flush><Table caption="Devices" head={["Device", "Since", "MRI"]} rows={devices.map((d) => [d.device_type, day(d.implanted_on), d.mri_safety])} /></Card>
      <Card title="Goals" flush><Table caption="Goals" head={["Goal", "By", "Status"]} rows={goals.map((g) => [g.goal_text, day(g.target_date), g.status])} /></Card>
      <Card title="Daily life">{social ? <Facts items={[["Smoking", social.smoking_status], ["Alcohol", social.alcohol_use], ["Work", social.occupation], ["Needs help with housing", need(social.housing_need)], ["Needs help with food", need(social.food_need)], ["Needs help with transport", need(social.transport_need)]]} /> : <Empty>Nothing recorded.</Empty>}</Card>
    </div>
  );
}
