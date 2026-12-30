import { startPlan, stopPlan } from "@/actions/portal";
import { day, money } from "@/lib/format";
import type { Row } from "@/lib/db";
import type { Lang, T } from "@/lib/i18n";
import { ActionForm, FormDialog } from "./client";
import { PayBill } from "./pay-bill";
import { Card, Hidden, Note, Status, Table } from "./ui";

/** Offers the plans where each month is at least $10, the same rule as in the database. */
export function PayLater({ claim, owes, t, lang }: { claim: number; owes: number; t: T; lang: Lang }) {
  const choices = [3, 6, 12].filter((n) => owes / n >= 10);
  if (!choices.length) return null;
  return (
    <FormDialog open={t("Pay over time")} title={t("Pay {amount} over time", { amount: money(owes, lang) })} action={startPlan} submit={t("Start the plan")} closeLabel={t("Close")}
      intro={<Note>{t("No interest and no fees. The first payment is due in 30 days. You can pay more or stop at any time.")}</Note>}>
      <Hidden name="claim" value={claim} />
      <fieldset className="grid gap-2">
        <legend className="mb-2 font-semibold">{t("How many months")}</legend>
        {choices.map((n, i) => (
          <label key={n} className="btn btn-plain justify-start has-checked:border-primary has-checked:bg-primary-soft">
            <input type="radio" name="months" value={n} defaultChecked={i === 0} required className="size-4 accent-[var(--primary)]" />
            <span className="flex-1 text-left">{t("{n} months", { n })}</span><span className="num">{t("{amount} a month", { amount: money(Math.round((owes / n) * 100) / 100, lang) })}</span>
          </label>
        ))}
      </fieldset>
    </FormDialog>
  );
}

export function PlanCard({ plan, parts, t, lang }: { plan: Row; parts: Row[]; t: T; lang: Lang }) {
  const next = parts.find((p) => p.left_to_pay > 0), done = parts.filter((p) => p.status === "Paid").length;
  return (
    <Card title={t("Payment plan")} flush action={plan.status === "Active" && <><ActionForm inline tone="plain" action={stopPlan} submit={t("Stop the plan")} confirm={t("Stop this plan?")}><Hidden name="claim" value={plan.claim_id} /></ActionForm>
      {next && <PayBill small claim={plan.claim_id} owes={plan.remaining} amount={next.left_to_pay} label={t("Pay the next {amount}", { amount: money(next.left_to_pay, lang) })} t={t} lang={lang} />}</>}>
      <div className="px-4 pt-4">
        <p className="font-semibold">{t("{done} of {n} payments made, {amount} left", { done, n: plan.months, amount: money(plan.remaining, lang) })}</p>
        <div aria-hidden className="mt-2 h-3 overflow-hidden rounded bg-line"><div className="h-full bg-primary" style={{ width: `${(plan.paid / plan.total) * 100}%` }} /></div>
      </div>
      <Table caption={t("Payment plan")} head={[t("Payment"), t("Due by"), t("Amount"), t("Status")]} rows={parts.map((p) => [`${p.n}`, day(p.due_date, lang), <><span className="num">{money(p.amount, lang)}</span>{p.left_to_pay > 0 && p.left_to_pay < p.amount && <span className="block text-sm text-muted">{t("{amount} left", { amount: money(p.left_to_pay, lang) })}</span>}</>, <Status key="s" value={p.status === "Late" ? "Missed" : p.status} label={t(p.status)} />])} />
    </Card>
  );
}
