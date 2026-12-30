import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, dayTime, frequency, route } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { dispense } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Badge, Card, Hidden, Input, Note, PageHead, Select, Stack, Table } from "@/components/ui";

export const metadata = { title: "Pharmacy" };
export default async function Pharmacy() {
  await staff("dispense_medications");
  const { t } = await getT();
  const [rows, stock, recent] = await Promise.all([
    q(`SELECT rx.*, m.med_name, m.strength, m.is_controlled, p.first_name, p.last_name, p.mrn, v.provider_name, f.n AS fills, f.last,
         (SELECT string_agg(al.allergen_name, ', ') FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE pa.patient_id = p.patient_id AND pa.status = 'Active') AS allergies,
         (SELECT message FROM clinical_alerts c WHERE c.prescription_id = rx.prescription_id AND c.status = 'Open' AND c.severity IN ('Contraindicated', 'Major') LIMIT 1) AS blocked
       FROM prescriptions rx JOIN medications m USING (medication_id) JOIN patients p USING (patient_id) LEFT JOIN v_provider v USING (provider_id) CROSS JOIN LATERAL (SELECT count(*) AS n, max(dispensed_at) AS last FROM medication_dispenses d WHERE d.prescription_id = rx.prescription_id) f
       WHERE rx.status = 'Active' AND (rx.end_date IS NULL OR rx.end_date >= current_date) AND f.n <= coalesce(rx.refills, 0) ORDER BY f.n, rx.prescribed_date DESC LIMIT 200`),
    q("SELECT s.stock_id, i.medication_id, f.facility_name || ', lot ' || s.lot_number || ', ' || s.quantity_on_hand || ' left' || coalesce(', expires ' || s.expiration_date, '') AS label FROM inventory_stock s JOIN inventory_items i USING (item_id) JOIN facilities f USING (facility_id) WHERE i.medication_id IS NOT NULL AND quantity_on_hand > 0 AND coalesce(expiration_date, current_date) >= current_date ORDER BY expiration_date"),
    q("SELECT d.*, m.med_name, m.strength, p.first_name, p.last_name, e.first_name || ' ' || e.last_name AS by FROM medication_dispenses d LEFT JOIN prescriptions rx USING (prescription_id) LEFT JOIN medication_orders o ON o.med_order_id = d.med_order_id LEFT JOIN encounters v ON v.encounter_id = o.encounter_id JOIN medications m ON m.medication_id = coalesce(rx.medication_id, o.medication_id) JOIN patients p ON p.patient_id = coalesce(rx.patient_id, v.patient_id) LEFT JOIN employees e ON e.employee_id = d.dispensed_by_employee_id ORDER BY dispensed_at DESC LIMIT 20"),
  ]);
  const table = (list: typeof rows, caption: string, empty: string) => <Table caption={caption} empty={empty} head={["Patient", "Medication", "Prescribed", ""]} rows={list.map((r) => {
    const lots = stock.filter((s) => s.medication_id === r.medication_id).map((s) => ({ value: s.stock_id as number, label: s.label as string }));
    return [<><strong>{r.first_name} {r.last_name}</strong><span className="block text-sm text-muted">{r.mrn}</span>{r.allergies && <span className="block text-sm font-semibold text-bad">Allergies: {r.allergies}</span>}</>,
      <><strong>{r.med_name} {r.strength}</strong> {r.is_controlled && <Badge tone="warn">Controlled</Badge>}<span className="block">{r.dose} {route(r.route)}, {frequency(r.frequency)}</span><span className="block text-sm text-muted">{r.quantity}. Filled {r.fills} of {(r.refills ?? 0) + 1}{r.last && `, last ${day(r.last)}`}</span>{r.blocked && <span className="block font-semibold text-bad">{r.blocked} A doctor must decide first.</span>}</>,
      `${day(r.prescribed_date)}, ${r.provider_name ?? ""}`,
      !r.blocked && <FormDialog key="a" small tone="primary" open={<>Dispense<span className="sr-only"> {r.med_name} for {r.first_name} {r.last_name}</span></>} title={`${r.med_name}, ${r.first_name} ${r.last_name}`} action={dispense} submit="Dispense"><Hidden name="rx" value={r.prescription_id} /><Note>{r.dose} {route(r.route)}, {frequency(r.frequency)}. {r.instructions}</Note><Select label="From stock" name="stock" placeholder="Not from tracked stock" defaultValue={lots[0]?.value ?? ""} options={lots} /><Input label="Quantity" name="quantity" type="number" min={1} max={1000} required defaultValue={parseInt(r.quantity) || 30} /></FormDialog>];
  })} />;
  return (
    <><PageHead title={t("Pharmacy")} />
      <Stack>
        <Card title="New prescriptions" flush>{table(rows.filter((r) => !r.fills), "New prescriptions", "Nothing new.")}</Card>
        <Card title="Refills available" flush>{table(rows.filter((r) => r.fills), "Refills", "No refills.")}</Card>
        <Card title="Latest dispensed" flush><Table caption="Latest dispensed" head={["When", "Patient", "Medication", "Quantity", "By"]} rows={recent.map((d) => [dayTime(d.dispensed_at), `${d.first_name} ${d.last_name}`, `${d.med_name} ${d.strength ?? ""}`, Number(d.quantity), d.by])} /></Card>
      </Stack></>
  );
}
