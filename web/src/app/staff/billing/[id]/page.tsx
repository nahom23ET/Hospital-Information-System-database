import Link from "next/link";
import { notFound } from "next/navigation";
import { saw } from "@/lib/access";
import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { day, dayTime, money } from "@/lib/format";
import { appealClaim, decideClaim, takePayment } from "@/actions/hospital";
import { FormDialog, PrintButton } from "@/components/client";
import { Area, Card, Facts, Hidden, Input, Note, PageHead, Pair, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Claim" };
export default async function Claim({ params }: { params: Promise<{ id: string }> }) {
  const me = await staff("view_claims");
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const c = await one("SELECT b.*, p.first_name, p.last_name, p.mrn, i.payer_name, i.plan_name FROM v_claim_balance b JOIN patients p USING (patient_id) LEFT JOIN insurance_plans i USING (insurance_id) WHERE claim_id = $1", [id]);
  if (!c) notFound();
  await saw(me, [c.patient_id], "Bill");
  const [plan, lines, payments, appeals] = await Promise.all([one("SELECT * FROM v_payment_plan WHERE claim_id = $1 AND status <> 'Stopped'", [id]), q("SELECT * FROM claim_lines WHERE claim_id = $1 ORDER BY line_number", [id]), q("SELECT * FROM payments WHERE claim_id = $1 ORDER BY payment_datetime DESC", [id]), q("SELECT * FROM claim_appeals WHERE claim_id = $1 ORDER BY appeal_level", [id])]);
  const claim = <Hidden name="claim" value={id} />, undecided = ["Submitted", "In Review", "Accepted", "Appealed"].includes(c.claim_status), pay = me.perms.has("process_payments");
  return (
    <><PageHead title={`Claim #${id}`} sub={`${c.first_name} ${c.last_name}, ${c.mrn}`}>
      {pay && undecided && <FormDialog tone="primary" open="Record insurer's answer" title="Insurer's answer" action={decideClaim} submit="Save" intro={`The claim is ${money(c.total_amount)}. Enter 0 if it was denied.`}>{claim}<Input label="Amount paid" name="paid" type="number" min={0} max={c.total_amount} step="0.01" required /><Pair><Input label="Denial code" name="code" maxLength={50} /><Input label="Denial reason" name="reason" maxLength={255} /></Pair></FormDialog>}
      {pay && c.patient_owes > 0 && <FormDialog tone="primary" open="Take a payment" title="Take a payment" action={takePayment} submit="Record payment" intro={<Note>This is pretend. Never enter real card details.</Note>}>{claim}<Pair><Input label="Amount" name="amount" type="number" min={0.01} max={c.patient_owes} step="0.01" required defaultValue={c.patient_owes} /><Select label="Paid with" name="method" required defaultValue="Cash" options={["Cash", "Check", "Credit Card", "Debit Card"]} /></Pair></FormDialog>}
      {me.perms.has("submit_claims") && c.claim_status === "Denied" && <FormDialog open="Appeal" title="Appeal the denial" action={appealClaim} submit="Send appeal">{claim}<Area label="Reason" name="reason" required maxLength={500} /></FormDialog>}
      <PrintButton /><Link className="btn btn-plain" href="/staff/billing">All claims</Link></PageHead>
      <Stack>
        <Card><Facts cols={3} items={[["Status", <Status key="s" value={c.claim_status} />], ["Insurer", [c.payer_name, c.plan_name].filter(Boolean).join(" ")], ["Sent", day(c.submitted_datetime)], ["Total", money(c.total_amount)], ["Insurer paid", money(c.insurance_paid)], ["Patient paid", money(c.patient_paid)], ["Left", money(c.balance)], ["Patient owes now", money(c.patient_owes)], ["Visit", `${c.encounter_type}, ${day(c.admit_datetime)}`], ...(c.denial_reason ? [["Denied because", `${c.denial_reason} (${c.denial_code})`] as [string, string]] : [])]} /></Card>
        {plan && <Note tone="good"><strong>Payment plan over {plan.months} months.</strong> {money(plan.paid)} of {money(plan.total)} paid.</Note>}
        <Card title="Lines" flush><Table caption="Claim lines" head={["Service", "Code", "Date", "Billed", "Contract price"]} empty="This claim came from the sample data without separate lines." rows={lines.map((l) => [l.description, l.code, day(l.service_date), money(l.billed_amount), l.expected_amount === null ? "No contract" : money(l.expected_amount)])} /></Card>
        <Card title="Payments" flush><Table caption="Payments" head={["When", "From", "How", "Amount", "Status", "Reference"]} empty="No payments yet." rows={payments.map((p) => [dayTime(p.payment_datetime), p.payment_source, p.payment_method, <strong key="a" className="num">{money(p.amount)}</strong>, <Status key="s" value={p.payment_status} />, p.transaction_reference])} /></Card>
        {appeals.length > 0 && <Card title="Appeals" flush><Table caption="Appeals" head={["Level", "Sent", "Reason", "Answer"]} rows={appeals.map((a) => [a.appeal_level, day(a.filed_on), a.reason, <Status key="s" value={a.outcome} />])} /></Card>}
      </Stack></>
  );
}
