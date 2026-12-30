import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { longDay, money, today } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { Bars, LineChart } from "@/components/charts";
import { PrintButton } from "@/components/client";
import { Card, PageHead, Stack, Stat } from "@/components/ui";

export const metadata = { title: "Dashboard" };
export default async function Dashboard() {
  await staff("view_reports");
  const { t } = await getT();
  const [n, visits, claims, alerts, safety, dx, beds, doctors] = await Promise.all([
    one(`SELECT (SELECT count(*) FROM encounters WHERE status = 'Open' AND deleted_at IS NULL) AS open, (SELECT count(*) FROM appointments WHERE appt_datetime::date = current_date AND status <> 'Cancelled') AS appts, (SELECT count(*) FROM beds WHERE status = 'Occupied' AND deleted_at IS NULL) AS used, (SELECT count(*) FROM beds WHERE deleted_at IS NULL) AS beds,
      (SELECT round(avg(extract(epoch FROM discharge_datetime - admit_datetime) / 86400)::numeric, 1)::float FROM encounters WHERE encounter_type = 'Inpatient' AND status = 'Closed' AND deleted_at IS NULL) AS stay, (SELECT coalesce(sum(amount), 0) FROM payments WHERE payment_status = 'Completed') AS paid, (SELECT coalesce(sum(balance), 0) FROM v_claim_balance) AS due,
      (SELECT round(100.0 * count(*) FILTER (WHERE claim_status = 'Denied' OR denial_code IS NOT NULL) / nullif(count(*), 0))::int FROM claims) AS denied, (SELECT round(100.0 * count(*) FILTER (WHERE status = 'NoShow') / nullif(count(*) FILTER (WHERE status IN ('NoShow', 'Completed')), 0))::int FROM appointments) AS noshow`),
    q("SELECT to_char(m, 'Mon YYYY') AS label, count(encounter_id) AS value FROM generate_series(date_trunc('month', current_date) - interval '11 months', current_date, interval '1 month') m LEFT JOIN encounters e ON date_trunc('month', admit_datetime) = m AND e.deleted_at IS NULL GROUP BY m ORDER BY m"),
    q("SELECT claim_status AS label, sum(total_amount) AS value FROM claims GROUP BY 1 ORDER BY 2 DESC"), q("SELECT alert_type AS label, count(*) AS value FROM clinical_alerts WHERE status = 'Open' GROUP BY 1 ORDER BY 2 DESC"), q("SELECT event_type AS label, count(*) AS value FROM safety_events GROUP BY 1 ORDER BY 2 DESC"),
    q("SELECT coalesce(i.description, d.description) AS label, count(DISTINCT d.encounter_id) AS value FROM diagnoses d LEFT JOIN icd10_codes i USING (icd10_code) GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT 8"),
    q("SELECT department_name AS label, count(*) AS value FROM beds JOIN rooms USING (room_id) JOIN departments USING (department_id) WHERE beds.status = 'Occupied' AND beds.deleted_at IS NULL GROUP BY 1 ORDER BY 2 DESC"), q("SELECT v.provider_name AS label, count(*) AS value FROM encounters e JOIN v_provider v ON v.provider_id = e.attending_provider_id WHERE e.deleted_at IS NULL GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT 8"),
  ]);
  const bars = (title: string, rows: typeof claims, format?: "money") => <Card><Bars title={title} rows={rows as never} format={format} /></Card>;
  return (
    <><PageHead title={t("Dashboard")} sub={longDay(today())}><PrintButton label="Print or save as PDF" /></PageHead>
      <Stack>
        <div className="grid grid-cols-2 gap-4 lg:grid-cols-4"><Stat label="Open visits" value={n!.open} /><Stat label="Beds in use" value={`${n!.used} of ${n!.beds}`} /><Stat label="Appointments today" value={n!.appts} /><Stat label="Average hospital stay" value={n!.stay === null ? "No data" : `${n!.stay} days`} /><Stat label="Payments received" value={money(n!.paid)} /><Stat label="Still to collect" value={money(n!.due)} /><Stat label="Claims denied" value={`${n!.denied ?? 0}%`} /><Stat label="Missed appointments" value={`${n!.noshow ?? 0}%`} /></div>
        <Card><LineChart title="Visits started each month" series={[{ name: "Visits", points: visits.map((v) => ({ x: v.label, y: v.value })) }]} /></Card>
        <div className="grid items-start gap-5 lg:grid-cols-2">{bars("Claims by status", claims, "money")}{bars("Most common diagnoses", dx)}{bars("Visits by doctor", doctors)}{bars("Beds in use by department", beds)}{bars("Open safety alerts", alerts)}{bars("Safety reports", safety)}</div>
      </Stack></>
  );
}
