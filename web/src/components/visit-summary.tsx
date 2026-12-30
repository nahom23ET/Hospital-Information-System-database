import Link from "next/link";
import { one, q } from "@/lib/db";
import { day, dayTime, frequency, route } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import { Card, Facts, PageHead, Stack, Table } from "./ui";
import { PrintButton } from "./client";

export async function loadVisit(id: string) {
  if (!/^\d{1,9}$/.test(id)) return null;
  const visit = await one(
    `SELECT e.*, p.mrn, p.first_name, p.last_name, p.dob, v.provider_name, v.specialty, d.department_name, f.facility_name FROM encounters e JOIN patients p USING (patient_id) LEFT JOIN v_provider v ON v.provider_id = e.attending_provider_id
     LEFT JOIN departments d ON d.department_id = e.department_id LEFT JOIN facilities f ON f.facility_id = d.facility_id WHERE e.encounter_id = $1 AND e.deleted_at IS NULL`, [id]);
  if (!visit) return null;
  const [dx, rx, labs, vitals, out, procs] = await Promise.all([
    q("SELECT DISTINCT coalesce(d.description, i.description) AS name, d.icd10_code FROM diagnoses d LEFT JOIN icd10_codes i USING (icd10_code) WHERE encounter_id = $1", [id]),
    q("SELECT p.*, m.med_name, m.strength FROM prescriptions p JOIN medications m USING (medication_id) WHERE encounter_id = $1 AND p.status <> 'Cancelled'", [id]),
    q("SELECT lt.test_name, lt.unit, lt.reference_range, r.result_value, r.flag FROM lab_results r JOIN lab_orders o USING (lab_order_id) JOIN lab_tests lt USING (lab_test_id) WHERE o.encounter_id = $1", [id]),
    one("SELECT * FROM vital_signs WHERE encounter_id = $1 ORDER BY recorded_at DESC LIMIT 1", [id]),
    one("SELECT * FROM discharge_notes WHERE encounter_id = $1 AND discharge_status <> 'Draft'", [id]),
    q("SELECT description, cpt_code FROM procedures WHERE encounter_id = $1", [id]),
  ]);
  return { visit, dx, rx, labs, vitals, out, procs };
}

export function VisitSummary({ data, t, lang, back }: { data: NonNullable<Awaited<ReturnType<typeof loadVisit>>>; t: T; lang: Lang; back: string }) {
  const { visit: v, dx, rx, labs, vitals, out, procs } = data;
  return (
    <>
      <PageHead title={t("Visit summary")} sub={`${v.first_name} ${v.last_name}, ${v.mrn}`}><Link className="btn btn-plain" href={back}>{t("Back")}</Link><PrintButton label={t("Print or save as PDF")} /></PageHead>
      <Stack>
        <Card><Facts cols={3} items={[[t("Visit"), t(v.encounter_type ?? "")], [t("Started"), dayTime(v.admit_datetime, lang)], [t("Ended"), v.discharge_datetime ? dayTime(v.discharge_datetime, lang) : t("Still open")], [t("Doctor"), v.provider_name], [t("Where"), [v.facility_name, v.department_name].filter(Boolean).join(", ")], [t("Date of birth"), day(v.dob, lang)]]} /></Card>
        {out && <Card title={t("What to do at home")}><div className="grid max-w-prose gap-3"><p>{out.instructions}</p>{out.medications_on_discharge && <p><strong>{t("Medications")}:</strong> {out.medications_on_discharge}</p>}{out.return_precautions && <p><strong>{t("When to call us")}:</strong> {out.return_precautions}</p>}{out.follow_up_date && <p><strong>{t("Follow-up")}:</strong> {day(out.follow_up_date, lang)}{out.follow_up_location && `, ${out.follow_up_location}`}</p>}</div></Card>}
        <Card title={t("Why you were seen")}>{dx.length ? <ul>{dx.map((d, i) => <li key={i}>{d.name} <span className="text-muted">({d.icd10_code})</span></li>)}</ul> : t("Not recorded")}{procs.length > 0 && <><h3 className="mt-4 font-semibold">{t("What was done")}</h3><ul>{procs.map((p, i) => <li key={i}>{p.description}</li>)}</ul></>}</Card>
        {vitals && <Card title={t("Measurements")}><Facts cols={3} items={([[t("Blood pressure"), vitals.systolic_bp && `${vitals.systolic_bp}/${vitals.diastolic_bp} mmHg`], [t("Heart rate"), vitals.heart_rate && `${vitals.heart_rate} bpm`], [t("Temperature"), vitals.temperature && `${vitals.temperature} °C`], [t("Oxygen"), vitals.oxygen_saturation && `${vitals.oxygen_saturation}%`], [t("Weight"), vitals.weight_kg && `${vitals.weight_kg} kg`]] as [string, string][]).filter(([, x]) => x)} /></Card>}
        {rx.length > 0 && <Card title={t("Prescriptions")} flush><Table caption={t("Prescriptions")} head={[t("Medication"), t("How to take it")]} rows={rx.map((r) => [<strong key="m">{r.med_name} {r.strength}</strong>, `${r.dose} ${t(route(r.route))}, ${t(frequency(r.frequency))}. ${r.instructions ?? ""}`])} /></Card>}
        {labs.length > 0 && <Card title={t("Lab results")} flush><Table caption={t("Lab results")} head={[t("Test"), t("Result"), t("Usual range")]} rows={labs.map((l) => [l.test_name, `${l.result_value} ${l.unit ?? ""}`, l.reference_range])} /></Card>}
      </Stack>
    </>
  );
}
