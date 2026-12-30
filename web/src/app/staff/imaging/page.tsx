import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { cancelScan, performScan, reportScan } from "@/actions/care";
import { ActionForm, FormDialog } from "@/components/client";
import { Area, Card, Hidden, Input, PageHead, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Scans" };
export default async function Imaging() {
  const me = await staff("perform_imaging", "read_imaging");
  const { t } = await getT();
  const rows = await q(
    `SELECT o.*, ip.procedure_name, ip.uses_contrast, p.first_name, p.last_name, p.mrn, v.provider_name, s.imaging_study_id, s.performed_at, s.accession_number, r.imaging_report_id, r.impression, r.is_critical,
       (SELECT message FROM clinical_alerts c WHERE c.imaging_order_id = o.imaging_order_id AND c.status = 'Open' AND c.severity IN ('Contraindicated', 'Major') LIMIT 1) AS blocked
     FROM imaging_orders o JOIN imaging_procedures ip USING (imaging_procedure_id) JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) LEFT JOIN v_provider v ON v.provider_id = o.ordered_by_provider_id
     LEFT JOIN imaging_studies s USING (imaging_order_id) LEFT JOIN imaging_reports r USING (imaging_study_id) ORDER BY array_position(ARRAY['STAT','Urgent','Routine'], o.priority), o.ordered_at DESC LIMIT 300`);
  const who = (r: (typeof rows)[number]) => <><strong>{r.first_name} {r.last_name}</strong><span className="block text-sm text-muted">{r.mrn}</span></>;
  const todo = rows.filter((r) => ["Ordered", "Scheduled"].includes(r.status)), read = rows.filter((r) => r.imaging_study_id && !r.imaging_report_id), done = rows.filter((r) => r.imaging_report_id).slice(0, 20);
  return (
    <>
      <PageHead title={t("Scans")} sub={`${todo.length} to do, ${read.length} to read`} />
      <Stack>
        <Card title="To do" flush><Table caption="Scans to do" head={["Patient", "Scan", "How soon", "Ordered", ""]} empty="No scans are waiting." rows={todo.map((r) => [who(r), <><strong>{r.procedure_name}</strong><span className="block text-sm">{r.reason}{r.uses_contrast && " Uses contrast."}</span>{r.blocked && <span className="block font-semibold text-bad">{r.blocked} A doctor must decide first.</span>}</>, <Status key="p" value={r.priority} />, `${dayTime(r.ordered_at)}, ${r.provider_name}`,
          me.perms.has("perform_imaging") && <div key="a" className="flex flex-wrap gap-2">{!r.blocked && <FormDialog small tone="primary" open={<>Scan done<span className="sr-only"> for {r.first_name} {r.last_name}</span></>} title={`${r.procedure_name}, ${r.first_name} ${r.last_name}`} action={performScan} submit="Save"><Hidden name="order" value={r.imaging_order_id} /><Input label="Number of images" name="images" type="number" min={1} max={5000} required defaultValue={2} /></FormDialog>}<ActionForm inline tone="plain" action={cancelScan} submit="Cancel" confirm="Cancel it?"><Hidden name="order" value={r.imaging_order_id} /></ActionForm></div>])} /></Card>
        <Card title="To read" flush><Table caption="Scans to read" head={["Patient", "Scan", "Done", ""]} empty="Every scan has a report." rows={read.map((r) => [who(r), <><strong>{r.procedure_name}</strong><span className="block text-sm">{r.reason}</span></>, dayTime(r.performed_at), me.perms.has("read_imaging") && me.providerId ? <FormDialog key="a" small tone="primary" open={<>Write report<span className="sr-only"> for {r.first_name} {r.last_name}</span></>} title={`${r.procedure_name}, ${r.first_name} ${r.last_name}`} action={reportScan} submit="Finish report"><Hidden name="study" value={r.imaging_study_id} /><Area label="What you see" name="findings" required /><Area label="Conclusion" name="impression" required rows={2} /><label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="critical" className="size-5" />Critical, and I told {r.provider_name}</label></FormDialog> : "Waiting for a doctor"])} /></Card>
        <Card title="Reported" flush><Table caption="Reported scans" head={["Patient", "Scan", "Conclusion"]} rows={done.map((r) => [who(r), `${r.procedure_name}, ${dayTime(r.performed_at)}`, <>{r.is_critical && <Status value="Severe" label="Critical" />} {r.impression}</>])} /></Card>
      </Stack>
    </>
  );
}
