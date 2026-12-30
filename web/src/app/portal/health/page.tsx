import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day } from "@/lib/format";
import { Card, PageHead, Stack, Status, Table } from "@/components/ui";
import { PrintButton } from "@/components/client";
import { LineChart } from "@/components/charts";

export const metadata: Metadata = { title: "My health" };

export default async function Health() {
  const me = await patient();
  const { t, lang } = await getT();
  const p = [me.patientId];
  const [problems, allergies, shots, vitals, devices, family] = await Promise.all([
    q("SELECT * FROM patient_problems WHERE patient_id = $1 ORDER BY status, onset_date DESC", p),
    q("SELECT a.allergen_name, pa.* FROM patient_allergies pa JOIN allergies a USING (allergy_id) WHERE pa.patient_id = $1 AND pa.status = 'Active'", p),
    q("SELECT i.*, v.vaccine_name FROM patient_immunizations i JOIN vaccines v USING (vaccine_id) WHERE patient_id = $1 ORDER BY administered_on DESC", p),
    q("SELECT v.* FROM vital_signs v LEFT JOIN encounters e USING (encounter_id) LEFT JOIN check_ins c ON c.checkin_id = v.checkin_id WHERE coalesce(e.patient_id, c.patient_id) = $1 AND systolic_bp IS NOT NULL ORDER BY recorded_at DESC LIMIT 20", p),
    q("SELECT * FROM patient_devices WHERE patient_id = $1 AND removed_on IS NULL", p),
    q("SELECT * FROM patient_family_history WHERE patient_id = $1", p),
  ]);
  const v = [...vitals].reverse();
  const kg = v.filter((x) => x.weight_kg);
  const chart = { tableLabel: t("Show as a table"), normalLabel: t("Usual range"), dateLabel: t("Date") };
  return (
    <>
      <PageHead title={t("My health")}><PrintButton label={t("Print")} /></PageHead>
      <Stack>
        {(v.length > 1 || kg.length > 1) && <Card title={t("Measurements")}><div className="grid gap-8 lg:grid-cols-2">
          <LineChart {...chart} title={t("Blood pressure")} unit="mmHg" series={[{ name: t("Upper"), points: v.map((x) => ({ x: day(x.recorded_at, lang), y: x.systolic_bp })) }, { name: t("Lower"), points: v.map((x) => ({ x: day(x.recorded_at, lang), y: x.diastolic_bp })) }]} />
          <LineChart {...chart} title={t("Weight")} unit="kg" series={[{ name: t("Weight"), points: kg.map((x) => ({ x: day(x.recorded_at, lang), y: x.weight_kg })) }]} /></div></Card>}
        <Card title={t("Conditions")} flush><Table caption={t("Conditions")} head={[t("Condition"), t("Since"), t("Status")]} empty={t("Nothing recorded.")} rows={problems.map((x) => [<strong key="n">{x.problem_name}</strong>, day(x.onset_date, lang), <Status key="s" value={x.status} label={t(x.status)} />])} /></Card>
        <Card title={t("Allergies")} flush><Table caption={t("Allergies")} head={[t("Allergy"), t("Reaction"), t("How serious")]} empty={t("No known allergies.")} rows={allergies.map((x) => [<strong key="n">{x.allergen_name}</strong>, x.reaction, <Status key="s" value={x.severity} label={t(x.severity ?? "")} />])} /></Card>
        <Card title={t("Vaccines")} flush><Table caption={t("Vaccines")} head={[t("Vaccine"), t("Date")]} empty={t("Nothing recorded.")} rows={shots.map((x) => [<strong key="n">{x.vaccine_name}</strong>, day(x.administered_on, lang)])} /></Card>
        {devices.length > 0 && <Card title={t("Implants and devices")} flush><Table caption={t("Implants and devices")} head={[t("Device"), t("Date")]} rows={devices.map((x) => [x.device_type, day(x.implanted_on, lang)])} /></Card>}
        {family.length > 0 && <Card title={t("Family history")} flush><Table caption={t("Family history")} head={[t("Relative"), t("Condition")]} rows={family.map((x) => [t(x.relationship), x.condition_name])} /></Card>}
      </Stack>
    </>
  );
}
