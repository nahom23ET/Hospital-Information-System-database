import { payBill } from "@/actions/portal";
import { money } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import { FormDialog } from "./client";
import { Hidden, Input, Note, Select } from "./ui";

export function PayBill({ claim, owes, amount = owes, label, t, lang, small }: { claim: number; owes: number; amount?: number; label?: string; t: T; lang: Lang; small?: boolean }) {
  return (
    <FormDialog small={small} tone="primary" open={label ?? t("Pay")} title={t("You owe {amount}", { amount: money(owes, lang) })} action={payBill} submit={t("Pay now")} closeLabel={t("Close")}
      intro={<Note tone="warn">{t("This is a demo. Don't enter card details: nothing is charged.")}</Note>}>
      <Hidden name="claim" value={claim} />
      <Input label={t("Amount")} name="amount" type="number" inputMode="decimal" step="0.01" min="0.01" max={owes} defaultValue={amount.toFixed(2)} required hint={t("You can pay part of it now.")} />
      <Select label={t("Pay with")} name="method" required defaultValue="Credit Card" options={[{ value: "Credit Card", label: t("Credit Card") }, { value: "Debit Card", label: t("Debit Card") }, { value: "ACH", label: t("ACH") }]} />
    </FormDialog>
  );
}
