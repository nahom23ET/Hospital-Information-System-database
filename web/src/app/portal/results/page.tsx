import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day } from "@/lib/format";
import { trends } from "@/lib/chart-data";
import { Card, PageHead, Stack, Status, Table } from "@/components/ui";
import { LineChart } from "@/components/charts";
import { ResultTrend } from "@/components/result-trend";
import { PrintButton } from "@/components/client";

export const metadata: Metadata = { title: "Test results" };

export default async function Results() {
  const me = await patient();
  const { t, lang } = await getT();
  const [labs, scans, waiting] = await Promise.all([
    q(`SELECT r.lab_result_id, r.lab_test_id, lt.test_name, lt.unit, lt.reference_range, r.result_value, r.flag, r.result_datetime FROM lab_results r JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) JOIN lab_tests lt USING (lab_test_id)
       WHERE e.patient_id = $1 ORDER BY r.result_datetime DESC, 1`, [me.patientId]),
    q(`SELECT o.imaging_order_id, p.procedure_name, s.performed_at, r.impression, r.reported_at FROM imaging_orders o JOIN encounters e USING (encounter_id) JOIN imaging_procedures p USING (imaging_procedure_id)
       LEFT JOIN imaging_studies s USING (imaging_order_id) LEFT JOIN imaging_reports r ON r.imaging_study_id = s.imaging_study_id AND r.status <> 'Preliminary' WHERE e.patient_id = $1 AND o.status <> 'Cancelled' ORDER BY o.ordered_at DESC`, [me.patientId]),
    q(`SELECT o.lab_order_id, o.order_datetime, string_agg(lt.test_name, ', ') AS tests FROM lab_orders o JOIN encounters e USING (encounter_id) JOIN lab_order_items i USING (lab_order_id) JOIN lab_tests lt USING (lab_test_id)
       WHERE e.patient_id = $1 AND o.status IN ('Pending', 'Ordered', 'Collected') AND NOT EXISTS (SELECT 1 FROM lab_results r WHERE r.lab_order_id = o.lab_order_id AND r.lab_test_id = i.lab_test_id) GROUP BY 1, 2 ORDER BY 2 DESC`, [me.patientId]),
  ]);
  return (
    <>
      <PageHead title={t("Test results")} sub={t("Your doctor can explain what a result means for you.")}><PrintButton label={t("Print")} /></PageHead>
      <Stack>
        {trends(labs, lang).length > 0 && <Card title={t("Changes over time")}><div className="grid gap-8 lg:grid-cols-2">{trends(labs, lang).map((c) => <LineChart key={c.name} title={c.name} unit={c.unit} band={c.band} series={[{ name: c.name, points: c.points }]} tableLabel={t("Show as a table")} normalLabel={t("Usual range")} dateLabel={t("Date")} />)}</div></Card>}
        <Card title={t("Lab results")} flush>
          <p className="px-4 pb-1 pt-3 text-sm text-muted">{t("Choose a result to see how it has changed.")}</p>
          <Table caption={t("Lab results")} head={[t("Test"), t("Result"), t("Usual range"), t("Compared with usual"), t("Date")]} empty={t("No test results yet.")}
            rows={labs.map((r) => [<ResultTrend key="t" row={r} all={labs} t={t} lang={lang} />, <span key="v" className="num font-semibold">{r.result_value} {r.unit}</span>, r.reference_range, <Status key="f" value={r.flag} label={t(r.flag ?? "")} />, day(r.result_datetime, lang)])} />
        </Card>
        {waiting.length > 0 && <Card title={t("Waiting for results")} flush><Table caption={t("Waiting for results")} head={[t("Test"), t("Ordered")]} rows={waiting.map((w) => [w.tests, day(w.order_datetime, lang)])} /></Card>}
        <Card title={t("Scans and X-rays")} flush>
          <Table caption={t("Scans and X-rays")} head={[t("Scan"), t("Date"), t("What it showed")]} empty={t("No scans yet.")} rows={scans.map((s) => [<strong key="n">{s.procedure_name}</strong>, day(s.performed_at, lang) || t("Not done yet"), s.impression ?? t("The report is not ready yet.")])} />
        </Card>
      </Stack>
    </>
  );
}
