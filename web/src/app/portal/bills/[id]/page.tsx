import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { patient } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day, money } from "@/lib/format";
import { Card, Facts, Note, PageHead, Stack, Table } from "@/components/ui";
import { PrintButton } from "@/components/client";
import { PayBill } from "@/components/pay-bill";
import { PayLater, PlanCard } from "@/components/payment-plan";

export const metadata: Metadata = { title: "Bill" };

export default async function Bill({ params }: { params: Promise<{ id: string }> }) {
  const me = await patient();
  const { t, lang } = await getT();
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const b = await one("SELECT b.*, i.payer_name, i.plan_name FROM v_claim_balance b LEFT JOIN insurance_plans i USING (insurance_id) WHERE claim_id = $1 AND patient_id = $2", [id, me.patientId]);
  if (!b) notFound();
  const [lines, pays, plan, parts] = await Promise.all([
    q("SELECT description, charge_type, charge_datetime, amount FROM charges WHERE encounter_id = $1 ORDER BY charge_datetime, charge_id", [b.encounter_id]),
    q("SELECT * FROM payments WHERE claim_id = $1 AND payment_status = 'Completed' ORDER BY payment_datetime", [id]),
    one("SELECT * FROM v_payment_plan WHERE claim_id = $1 AND status <> 'Stopped'", [id]),
    q("SELECT * FROM v_plan_installment i WHERE claim_id = $1 AND plan_id = (SELECT max(plan_id) FROM payment_plans WHERE claim_id = $1 AND stopped_at IS NULL) ORDER BY n", [id]),
  ]);
  const listed = lines.reduce((s, l) => s + l.amount, 0);
  return (
    <>
      <PageHead title={t("Bill for {date}", { date: day(b.admit_datetime, lang) })} sub={`${me.name}, #${b.claim_id}`}><Link className="btn btn-plain" href="/portal/bills">{t("Back")}</Link><PrintButton label={t("Print or save as PDF")} />{b.patient_owes > 0 && <PayBill claim={b.claim_id} owes={b.patient_owes} t={t} lang={lang} />}{!plan && <PayLater claim={b.claim_id} owes={b.patient_owes} t={t} lang={lang} />}</PageHead>
      <Stack>
        <Card><Facts cols={3} items={[[t("Total"), money(b.total_amount, lang)], [t("Insurance paid"), money(b.insurance_paid, lang)], [t("You paid"), money(b.patient_paid, lang)], [t("You owe"), money(b.patient_owes, lang)], [t("Insurance"), b.payer_name && `${b.payer_name}, ${b.plan_name}`]]} /></Card>
        {plan && <PlanCard plan={plan} parts={parts} t={t} lang={lang} />}
        {b.denial_reason && <Note tone="warn"><strong>{t("Your insurance did not pay this bill.")}</strong> {b.denial_reason}. {t("Call our billing office if you think this is wrong.")}</Note>}
        <Card title={t("What this is for")} flush><Table caption={t("What this is for")} head={[t("Item"), t("Date"), t("Amount")]} rows={lines.map((l) => [l.description, day(l.charge_datetime, lang), money(l.amount, lang)])} />{Math.abs(listed - b.total_amount) > 0.01 && <p className="px-4 pb-4 text-sm text-muted">{t("The billed total can differ from the list when a price was agreed with your insurance.")}</p>}</Card>
        <Card title={t("Payments")} flush><Table caption={t("Payments")} head={[t("Date"), t("Paid by"), t("Amount"), t("Receipt number")]} empty={t("No payments yet.")} rows={pays.map((p) => [day(p.payment_datetime, lang), p.payment_source === "Patient" ? t("You") : t("Insurance"), money(p.amount, lang), p.transaction_reference])} /></Card>
      </Stack>
    </>
  );
}
