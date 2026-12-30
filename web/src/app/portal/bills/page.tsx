import type { Metadata } from "next";
import Link from "next/link";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day, money } from "@/lib/format";
import { Card, PageHead, Stack, Stat, Status, Table } from "@/components/ui";
import { PayBill } from "@/components/pay-bill";

export const metadata: Metadata = { title: "Bills" };

export default async function Bills() {
  const me = await patient();
  const { t, lang } = await getT();
  const [bills, paid, plans] = await Promise.all([
    q("SELECT b.*, i.payer_name FROM v_claim_balance b LEFT JOIN insurance_plans i USING (insurance_id) WHERE patient_id = $1 ORDER BY admit_datetime DESC", [me.patientId]),
    q("SELECT * FROM payments WHERE patient_id = $1 AND payment_source = 'Patient' AND payment_status = 'Completed' ORDER BY payment_datetime DESC", [me.patientId]),
    q("SELECT DISTINCT ON (claim_id) i.* FROM v_plan_installment i JOIN v_payment_plan p USING (plan_id) WHERE i.patient_id = $1 AND p.status = 'Active' AND i.left_to_pay > 0 ORDER BY i.claim_id, n", [me.patientId]),
  ]);
  const owes = bills.reduce((s, b) => s + b.patient_owes, 0);
  const onPlan = (id: number) => plans.find((p) => p.claim_id === id);
  const waiting = bills.filter((b) => ["Submitted", "In Review", "Accepted", "Appealed"].includes(b.claim_status));
  return (
    <>
      <PageHead title={t("Bills")} sub={t("Payments here are pretend. No card is charged.")}><Link className="btn btn-plain" href="/portal/bills/estimate">{t("Check a price")}</Link></PageHead>
      <Stack>
        <div className="grid gap-4 sm:grid-cols-2"><Stat label={t("You owe")} value={money(owes, lang)} /><Stat label={t("Waiting for insurance")} value={waiting.length} note={t("You don't need to pay these yet.")} /></div>
        <Card title={t("Your bills")} flush>
          <Table caption={t("Your bills")} head={[t("Visit"), t("Total"), t("Insurance paid"), t("You owe"), t("Status"), ""]} empty={t("You have no bills.")}
            rows={bills.map((b) => [<><strong>{day(b.admit_datetime, lang)}</strong><br /><span className="text-sm text-muted">{t(b.encounter_type)}</span></>, <span key="t" className="num">{money(b.total_amount, lang)}</span>, <span key="i" className="num">{money(b.insurance_paid, lang)}</span>, <strong key="o" className="num">{money(b.patient_owes, lang)}</strong>,
              b.patient_owes > 0 ? onPlan(b.claim_id) ? <><Status value="Active" label={t("Payment plan")} /><span className="mt-1 block text-sm">{t("Next: {amount} by {date}", { amount: money(onPlan(b.claim_id)!.left_to_pay, lang), date: day(onPlan(b.claim_id)!.due_date, lang) })}</span></> : <Status key="s" value="Pending" label={t("To pay")} /> : waiting.includes(b) ? <Status key="s" value="Submitted" label={t("With insurance")} /> : <Status key="s" value="Paid" label={t("Paid")} />,
              <div key="a" className="flex flex-wrap items-center gap-3">{b.patient_owes > 0 && <PayBill claim={b.claim_id} owes={b.patient_owes} t={t} lang={lang} small />}<Link className="link" href={`/portal/bills/${b.claim_id}`}>{t("Details")}<span className="sr-only"> {day(b.admit_datetime, lang)}</span></Link></div>])} />
        </Card>
        <Card title={t("Payments you made")} flush><Table caption={t("Payments you made")} head={[t("Date"), t("Amount"), t("Paid with"), t("Receipt number")]} empty={t("No payments yet.")} rows={paid.map((p) => [day(p.payment_datetime, lang), money(p.amount, lang), t(p.payment_method), p.transaction_reference])} /></Card>
      </Stack>
    </>
  );
}
