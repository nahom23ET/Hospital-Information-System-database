import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { collectSample, enterResults } from "@/actions/care";
import { FormDialog } from "@/components/client";
import { Card, Hidden, Input, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Lab work" };
export default async function Labs() {
  await staff("update_lab_results");
  const { t } = await getT();
  const rows = await q(
    `SELECT o.*, p.first_name, p.last_name, p.mrn, v.provider_name, (SELECT barcode FROM specimens s WHERE s.lab_order_id = o.lab_order_id ORDER BY specimen_id DESC LIMIT 1) AS barcode,
       (SELECT json_agg(json_build_object('id', t.lab_test_id, 'name', t.test_name, 'unit', t.unit, 'ref', t.reference_range, 'value', r.result_value, 'flag', r.flag) ORDER BY t.test_name) FROM lab_order_items i JOIN lab_tests t USING (lab_test_id) LEFT JOIN lab_results r ON r.lab_order_id = i.lab_order_id AND r.lab_test_id = i.lab_test_id WHERE i.lab_order_id = o.lab_order_id) AS tests
     FROM lab_orders o JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) LEFT JOIN v_provider v ON v.provider_id = o.ordered_by_provider_id ORDER BY order_datetime DESC LIMIT 300`);
  type Test = { id: number; name: string; unit?: string; ref?: string; value?: string; flag?: string };
  const names = (r: (typeof rows)[number]) => ((r.tests ?? []) as Test[]).map((x) => x.name).join(", ");
  const who = (r: (typeof rows)[number]) => <><strong>{r.first_name} {r.last_name}</strong><span className="block text-sm text-muted">{r.mrn}</span></>;
  const collect = rows.filter((r) => ["Pending", "Ordered"].includes(r.status)), run = rows.filter((r) => r.status === "Collected"), done = rows.filter((r) => r.status === "Resulted").slice(0, 20);
  return (
    <>
      <PageHead title={t("Lab work")} sub={`${collect.length} to collect, ${run.length} to run`} />
      <Stack>
        <Card title="To collect" flush><Table caption="Samples to collect" head={["Patient", "Tests", "Ordered", ""]} empty="Every sample is collected." rows={collect.map((r) => [who(r), names(r), `${dayTime(r.order_datetime)}, ${r.provider_name}`, <FormDialog key="a" small tone="primary" open={<>Collect<span className="sr-only"> from {r.first_name} {r.last_name}</span></>} title={`Collect from ${r.first_name} ${r.last_name}`} action={collectSample} submit="Sample collected"><Hidden name="order" value={r.lab_order_id} /><p>{names(r)}</p><Select label="Sample" name="kind" required defaultValue="Blood" options={["Blood", "Urine", "Swab", "Other"]} /></FormDialog>])} /></Card>
        <Card title="To run" flush><Table caption="Samples to run" head={["Patient", "Tests", "Sample", ""]} empty="No samples are waiting." rows={run.map((r) => [who(r), names(r), r.barcode, <FormDialog key="a" small tone="primary" open={<>Enter results<span className="sr-only"> for {r.first_name} {r.last_name}</span></>} title={`Results for ${r.first_name} ${r.last_name}`} action={enterResults} submit="Save results" intro="High and low are worked out from the usual range."><Hidden name="order" value={r.lab_order_id} />{((r.tests ?? []) as Test[]).filter((x) => !x.value).map((x) => <Input key={x.id} label={`${x.name}${x.unit ? ` (${x.unit})` : ""}`} name={`t${x.id}`} maxLength={50} autoComplete="off" hint={x.ref ? `Usual range ${x.ref}` : undefined} />)}</FormDialog>])} /></Card>
        <Card title="Finished" flush><Table caption="Finished" head={["Patient", "Results", "Ordered"]} rows={done.map((r) => [who(r), <ul key="u">{((r.tests ?? []) as Test[]).map((x) => <li key={x.id}>{x.name}: <strong className="num">{x.value} {x.unit}</strong> {x.flag && x.flag !== "Normal" && <Status value={x.flag} />}</li>)}</ul>, dayTime(r.order_datetime)])} /></Card>
      </Stack>
    </>
  );
}
