import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, money } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { decideApproval, submitClaim } from "@/actions/hospital";
import { ActionForm, FormDialog } from "@/components/client";
import { Card, Hidden, Input, PageHead, Select, Stack, Stat, Status, Table, Tabs } from "@/components/ui";

export const metadata = { title: "Billing" };
const VIEWS = [["open", "With the insurer"], ["ready", "Ready to send"], ["Denied", "Denied"], ["owing", "Patients who owe"], ["plans", "Payment plans"], ["all", "All claims"], ["approvals", "Approvals"]] as const;
export default async function Billing({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_claims");
  const { t } = await getT();
  const asked = (await searchParams).view, view = VIEWS.find(([k]) => k === asked)?.[0] ?? "open";
  const [sum] = await q("SELECT coalesce(sum(patient_owes), 0) AS owed, coalesce(sum(balance) FILTER (WHERE claim_status IN ('Submitted','In Review','Accepted','Appealed')), 0) AS waiting, coalesce(sum(balance) FILTER (WHERE claim_status = 'Denied'), 0) AS denied, coalesce(sum(insurance_paid + patient_paid), 0) AS paid FROM v_claim_balance");
  return (
    <><PageHead title={t("Billing")} sub="Payments here are pretend. No money moves." />
      <Stack>
        <div className="grid grid-cols-2 gap-4 lg:grid-cols-4"><Stat label="Waiting for insurers" value={money(sum.waiting)} /><Stat label="Owed by patients" value={money(sum.owed)} /><Stat label="Denied" value={money(sum.denied)} /><Stat label="Paid so far" value={money(sum.paid)} /></div>
        <div><Tabs label="Billing" current={view} items={VIEWS.map(([key, label]) => ({ key, label, href: `?view=${key}` }))} />
          {view === "ready" ? <Ready can={me.perms.has("submit_claims")} /> : view === "plans" ? <Plans /> : view === "approvals" ? <Approvals can={me.perms.has("manage_prior_authorizations")} /> : <Claims view={view} />}</div>
      </Stack></>
  );
}
async function Claims({ view }: { view: string }) {
  const where = { open: "b.claim_status IN ('Submitted','In Review','Accepted','Appealed')", Denied: "b.claim_status = 'Denied'", owing: "b.patient_owes > 0", all: "true" }[view]!;
  const rows = await q(`SELECT b.*, p.first_name, p.last_name, p.mrn, i.payer_name FROM v_claim_balance b JOIN patients p USING (patient_id) LEFT JOIN insurance_plans i USING (insurance_id) WHERE ${where} ORDER BY ${view === "owing" ? "patient_owes DESC" : "submitted_datetime DESC NULLS LAST"} LIMIT 200`);
  return <Card flush><Table caption="Claims" empty="No claims here." head={["Claim", "Patient", "Insurer", "Total", view === "owing" ? "Patient owes" : "Left", "Status"]} rows={rows.map((c) => [<Link key="l" className="link font-semibold" href={`/staff/billing/${c.claim_id}`}>#{c.claim_id}</Link>, `${c.first_name} ${c.last_name}, ${c.mrn}`, <>{c.payer_name}<span className="block text-sm text-muted">{c.submitted_datetime && `Sent ${day(c.submitted_datetime)}`}</span></>, <><span className="num">{money(c.total_amount)}</span><span className="block text-sm text-muted">{money(c.insurance_paid + c.patient_paid)} paid</span></>, <strong key="b" className="num">{money(view === "owing" ? c.patient_owes : c.balance)}</strong>, <><Status value={c.claim_status} />{c.denial_reason && <span className="mt-1 block text-sm">{c.denial_reason}</span>}</>])} /></Card>;
}
async function Plans() {
  const rows = await q(`SELECT p.*, x.first_name, x.last_name, x.mrn, n.due_date, n.left_to_pay, n.status AS next_status FROM v_payment_plan p JOIN patients x USING (patient_id)
    LEFT JOIN LATERAL (SELECT * FROM v_plan_installment i WHERE i.plan_id = p.plan_id AND i.left_to_pay > 0 ORDER BY n LIMIT 1) n ON true ORDER BY (p.status = 'Active') DESC, n.due_date, p.plan_id DESC LIMIT 200`);
  return <Card flush><Table caption="Payment plans" empty="Nobody pays in parts yet." head={["Claim", "Patient", "Plan", "Paid", "Next payment", "Status"]} rows={rows.map((p) => [<Link key="l" className="link font-semibold" href={`/staff/billing/${p.claim_id}`}>#{p.claim_id}</Link>, `${p.first_name} ${p.last_name}, ${p.mrn}`, `${money(p.total)} over ${p.months} months`, money(p.paid), p.status === "Active" && p.due_date ? `${money(p.left_to_pay)} by ${day(p.due_date)}` : "", <Status key="s" value={p.status === "Active" && p.next_status === "Late" ? "Missed" : p.status === "Finished" ? "Paid" : p.status} label={p.status === "Active" && p.next_status === "Late" ? "Late" : p.status} />])} /></Card>;
}
async function Ready({ can }: { can: boolean }) {
  const rows = await q(`SELECT e.encounter_id, e.encounter_type, e.discharge_datetime, p.first_name, p.last_name, p.mrn, c.total, c.n, (SELECT i.payer_name FROM patient_insurance pi JOIN insurance_plans i USING (insurance_id) WHERE pi.patient_id = e.patient_id AND pi.deleted_at IS NULL AND (pi.effective_date IS NULL OR pi.effective_date <= current_date) AND (pi.expiration_date IS NULL OR pi.expiration_date >= current_date) ORDER BY is_primary DESC, patient_insurance_id LIMIT 1) AS payer
    FROM encounters e JOIN patients p USING (patient_id) JOIN LATERAL (SELECT sum(amount) AS total, count(*) AS n FROM charges WHERE encounter_id = e.encounter_id) c ON c.total > 0
    WHERE e.status = 'Closed' AND e.deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM claims x WHERE x.encounter_id = e.encounter_id) ORDER BY discharge_datetime DESC LIMIT 200`);
  return <Card flush><Table caption="Visits ready to bill" empty="Every finished visit has a claim." head={["Visit", "Patient", "Insurer", "Charges", ""]} rows={rows.map((e) => [`${e.encounter_type}, ended ${day(e.discharge_datetime)}`, `${e.first_name} ${e.last_name}, ${e.mrn}`, e.payer ?? <Status key="n" value="Missed" label="No insurance" />, `${money(e.total)} in ${e.n} lines`, can && e.payer && <ActionForm key="a" inline action={submitClaim} submit="Send claim" busy="Sending…"><Hidden name="visit" value={e.encounter_id} /></ActionForm>])} /></Card>;
}
async function Approvals({ can }: { can: boolean }) {
  const rows = await q("SELECT a.*, p.first_name, p.last_name, p.mrn, i.payer_name, v.provider_name FROM prior_authorizations a JOIN patients p USING (patient_id) LEFT JOIN insurance_plans i USING (insurance_id) LEFT JOIN v_provider v ON v.provider_id = a.requested_by_provider_id ORDER BY (a.status = 'Pending') DESC, requested_at DESC");
  return <Card flush><Table caption="Insurer approvals" head={["Patient", "Procedure code", "Insurer", "Asked", "Status", ""]} rows={rows.map((a) => [`${a.first_name} ${a.last_name}, ${a.mrn}`, a.code, a.payer_name, `${day(a.requested_at)}, ${a.provider_name ?? ""}`, <><Status value={a.status} /><span className="block text-sm">{a.authorization_number ? `${a.authorization_number}, until ${day(a.valid_to)}` : a.denial_reason}</span></>, can && a.status === "Pending" && <FormDialog key="f" small tone="primary" open="Record answer" title="Insurer's answer" action={decideApproval} submit="Save"><Hidden name="id" value={a.authorization_id} /><Select label="Answer" name="to" required placeholder="Choose" options={["Approved", "Denied"]} /><Input label="Approval number, or the reason for a denial" name="detail" required maxLength={255} /></FormDialog>])} /></Card>;
}
