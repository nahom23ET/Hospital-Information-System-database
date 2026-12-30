import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { changeOrder, endPrescription, reviewAlert } from "@/actions/care";
import { ActionForm, FormDialog } from "@/components/client";
import { Area, Card, Empty, Hidden, PageHead, Stack, Status, Tabs } from "@/components/ui";

export const metadata = { title: "Safety alerts" };
export default async function Alerts({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_alerts");
  const { t } = await getT();
  const show = (await searchParams).show === "reviewed" ? "reviewed" : "open";
  const rows = await q(
    `SELECT a.*, p.first_name, p.last_name, p.mrn, v.provider_name, coalesce(o.status, rx.status) AS drug_status FROM clinical_alerts a JOIN patients p USING (patient_id) LEFT JOIN v_provider v ON v.provider_id = a.reviewed_by_provider_id
     LEFT JOIN medication_orders o ON o.med_order_id = a.med_order_id LEFT JOIN prescriptions rx ON rx.prescription_id = a.prescription_id
     WHERE ${show === "open" ? "a.status = 'Open'" : "a.status = 'Overridden'"} ORDER BY array_position(ARRAY['Contraindicated','Major','Moderate','Minor'], a.severity), a.created_at DESC LIMIT 100`);
  const decide = me.perms.has("override_clinical_alerts") && me.providerId !== null;
  return (
    <>
      <PageHead title={t("Safety alerts")} sub="Contraindicated and major alerts stop a medication or scan until a doctor decides." />
      <Tabs label="Alerts" current={show} items={[{ key: "open", label: "Open", href: "?" }, { key: "reviewed", label: "Reviewed", href: "?show=reviewed" }]} />
      <Stack>
        {!rows.length && <Card><Empty>{show === "open" ? "No open alerts." : "Nothing reviewed yet."}</Empty></Card>}
        {rows.map((a) => <article key={a.alert_id} className={`card border-l-4 p-4 ${["Contraindicated", "Major"].includes(a.severity) ? "border-l-bad" : "border-l-warn"}`}>
          <div className="flex flex-wrap items-center gap-2"><Status value={a.severity} /><span className="font-semibold">{a.alert_type}</span><span className="text-sm text-muted">{dayTime(a.created_at)}</span></div>
          <h2 className="mt-2 text-lg font-bold"><Link className="link" href={`/staff/patients/${a.patient_id}`}>{a.first_name} {a.last_name}</Link> <span className="font-normal text-muted">{a.mrn}</span></h2>
          <p className="max-w-prose">{a.message}</p>
          {a.override_reason && <p className="mt-2 max-w-prose"><strong>{a.provider_name} approved it:</strong> {a.override_reason}</p>}
          {decide && show === "open" && <div className="no-print mt-3 flex flex-wrap gap-2">
            {a.med_order_id && ["Active", "OnHold"].includes(a.drug_status) && <ActionForm inline tone="bad" action={changeOrder} submit="Stop the medication" confirm="Stop it?"><Hidden name="id" value={a.med_order_id} /><Hidden name="to" value="Stopped" /></ActionForm>}
            {a.prescription_id && a.drug_status === "Active" && <ActionForm inline tone="bad" action={endPrescription} submit="Stop the prescription" confirm="Stop it?"><Hidden name="id" value={a.prescription_id} /></ActionForm>}
            <FormDialog small open="Keep it, with a reason" title="Keep this order" action={reviewAlert} submit="Save my reason"><Hidden name="id" value={a.alert_id} /><p>{a.message}</p><Area label="Why it is still right for this patient" name="reason" required maxLength={255} /></FormDialog>
          </div>}
        </article>)}
      </Stack>
    </>
  );
}
