import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day, frequency, route } from "@/lib/format";
import { Card, Hidden, PageHead, Stack, Status, Table } from "@/components/ui";
import { ActionForm, PrintButton } from "@/components/client";
import { askRefill } from "@/actions/portal";

export const metadata: Metadata = { title: "Medications" };

export default async function Medications() {
  const me = await patient();
  const { t, lang } = await getT();
  const [rx, home, allergies] = await Promise.all([
    q(`SELECT p.*, m.med_name, m.strength, v.provider_name, (p.status = 'Active' AND (p.end_date IS NULL OR p.end_date >= current_date)) AS current,
              greatest(coalesce(p.refills, 0) - greatest((SELECT count(*) FROM medication_dispenses d WHERE d.prescription_id = p.prescription_id) - 1, 0), 0) AS refills_left
       FROM prescriptions p JOIN medications m USING (medication_id) JOIN v_provider v USING (provider_id) WHERE p.patient_id = $1 ORDER BY current DESC, p.prescribed_date DESC`, [me.patientId]),
    q("SELECT h.*, m.med_name, m.strength FROM patient_home_medications h JOIN medications m USING (medication_id) WHERE h.patient_id = $1 AND (h.stopped_on IS NULL OR h.stopped_on > current_date)", [me.patientId]),
    q("SELECT a.allergen_name, pa.reaction, pa.severity FROM patient_allergies pa JOIN allergies a USING (allergy_id) WHERE pa.patient_id = $1 AND pa.status = 'Active'", [me.patientId]),
  ]);
  const now = rx.filter((r) => r.current), past = rx.filter((r) => !r.current);
  return (
    <>
      <PageHead title={t("Medications")} sub={t("Never stop a medication without asking your doctor.")}><PrintButton label={t("Print this list")} /></PageHead>
      <Stack>
        <Card title={t("Prescriptions you take now")} flush>
          <Table caption={t("Prescriptions you take now")} head={[t("Medication"), t("How to take it"), t("Prescribed by"), t("Refills left"), ""]} empty={t("No active prescriptions.")}
            rows={now.map((r) => [<strong key="m">{r.med_name} {r.strength}</strong>, <>{r.dose} {t(route(r.route))}, {t(frequency(r.frequency))}<br /><span className="text-muted">{r.instructions}</span></>, r.provider_name, r.refills_left,
              <ActionForm key="a" inline tone="plain" action={askRefill} submit={t("Ask for a refill")} busy={t("Sending…")}><Hidden name="id" value={r.prescription_id} /></ActionForm>])} />
        </Card>
        {home.length > 0 && <Card title={t("Other medications you told us about")} flush><Table caption={t("Other medications you told us about")} head={[t("Medication"), t("How to take it")]} rows={home.map((h) => [<strong key="m">{h.med_name} {h.strength}</strong>, `${h.dose ?? ""} ${t(frequency(h.frequency))}`])} /></Card>}
        <Card title={t("Allergies")}>{allergies.length ? <ul className="grid gap-2">{allergies.map((a, i) => <li key={i} className="flex flex-wrap items-center gap-2"><strong>{a.allergen_name}</strong>{a.reaction} <Status value={a.severity} label={t(a.severity ?? "")} /></li>)}</ul> : t("No known allergies.")}</Card>
        {past.length > 0 && <Card title={t("Past prescriptions")} flush><Table caption={t("Past prescriptions")} head={[t("Medication"), t("Started"), t("Status")]} rows={past.map((r) => [`${r.med_name} ${r.strength}`, day(r.start_date, lang), <Status key="s" value={r.status} label={t(r.status)} />])} /></Card>}
      </Stack>
    </>
  );
}
