import { one, q } from "@/lib/db";
import { money } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import { AutoSubmit } from "./client";
import { Badge, Card, Input, Note, Pair, Stack } from "./ui";

export type PriceSearch = { service?: string; plan?: string; met?: string; spent?: string };
export type OwnPlan = { insurance_id: number; deductible_met: number; spent: number };
const amount = (v?: string) => { const n = Number(v); return Number.isFinite(n) ? Math.min(Math.max(n, 0), 1_000_000) : 0; };

/** Choose a service and an insurance plan to see the likely cost and how it is worked out. In the portal `own` holds the patient's plan and what they have paid this year. On the public site the visitor types it in. */
export async function PriceCheck({ search, own, t, lang }: { search: PriceSearch; own?: OwnPlan; t: T; lang: Lang }) {
  const [services, plans] = await Promise.all([q("SELECT * FROM service_prices ORDER BY kind, price"), q("SELECT insurance_id, payer_name, plan_name FROM insurance_plans JOIN plan_benefits USING (insurance_id) ORDER BY payer_name, plan_name")]);
  const s = services.find((x) => x.code === search.service);
  const plan = plans.find((x) => String(x.insurance_id) === (search.plan ?? String(own?.insurance_id ?? "")));
  const mine = !!plan && plan.insurance_id === own?.insurance_id;
  const met = mine ? own!.deductible_met : amount(search.met), spent = mine ? own!.spent : Math.max(amount(search.spent), met);
  const estimate = (inNetwork: boolean | null, m = met, p = spent) => one("SELECT * FROM estimate_price($1, $2, $3, $4, $5)", [s!.code, plan!.insurance_id, m, p, inNetwork]);
  // Payments outside the network are counted separately, so the comparison starts from nothing paid.
  const [e, outside] = s && plan ? await Promise.all([estimate(null), estimate(false, 0, 0)]) : [];
  const $ = (v: number) => money(v, lang);
  const you = e ? e.you_pay : s?.price ?? 0, total = e ? e.you_pay + e.insurer_pays : you, share = total ? Math.round((you / total) * 100) : 100;
  const covered = e && !["Not covered", "Other care only"].includes(e.rule);
  const steps: [string, number][] = !covered ? [] : [
    [t("Full price"), e.full_price], [t("Price your insurance agrees to"), e.agreed_price],
    ...(e.deductible_part > 0 ? [[t("You pay first, until your yearly deductible is met"), e.deductible_part]] : []),
    ...(e.rule === "Copay" ? [[t("Your fixed price for this visit"), e.share_part]] : []),
    ...(e.rule === "Percent" && e.agreed_price > e.deductible_part ? [[t("Your {n}% of the remaining {amount}", { n: e.percent, amount: $(e.agreed_price - e.deductible_part) }), e.share_part]] : []),
    ...(e.limit_saving > 0 ? [[t("Taken off because you reach your yearly limit"), -e.limit_saving]] : []),
    ...(e.extra_part > 0 ? [[t("Extra the hospital can bill you outside your network"), e.extra_part]] : []),
    [t("Your insurance pays"), e.insurer_pays],
  ] as [string, number][];
  const why = !e ? t("This is the full price without insurance. You can pay a bill over 3, 6 or 12 months.")
    : e.rule === "Other care only" ? t("This plan does not pay for this kind of care. Medicare Part A is for hospital stays and Part D is for medicines.")
    : e.rule === "Not covered" ? t("Your plan does not pay for care at this hospital unless it is an emergency.")
    : e.rule === "Preventive" ? t("Preventive care like this is free inside your network, even before you meet your deductible.")
    : e.is_emergency && !e.in_network ? t("In an emergency you pay the same as inside your network. That is the law.") : "";
  return (
    <Stack>
      <Card>
        <AutoSubmit className="grid gap-4">
          <Pair>
            <div><label className="label" htmlFor="service">{t("What do you need?")}</label>
              <select className="input" id="service" name="service" defaultValue={s?.code ?? ""} key={s?.code}><option value="">{t("Choose a service")}</option>
                {["Visits", "Scans", "Tests", "Treatments"].map((k) => <optgroup key={k} label={t(k)}>{services.filter((x) => x.kind === k).map((x) => <option key={x.code} value={x.code}>{t(x.service_name)}</option>)}</optgroup>)}</select></div>
            <div><label className="label" htmlFor="plan">{t("Your insurance")}</label>
              <select className="input" id="plan" name="plan" defaultValue={plan?.insurance_id ?? ""} key={plan?.insurance_id}><option value="">{t("I have no insurance")}</option>
                {[...new Set(plans.map((x) => x.payer_name as string))].map((p) => <optgroup key={p} label={p}>{plans.filter((x) => x.payer_name === p).map((x) => <option key={x.insurance_id} value={x.insurance_id}>{x.payer_name}, {x.plan_name}</option>)}</optgroup>)}</select></div>
          </Pair>
          {plan && !mine && (
            <Pair>
              <Input label={t("Paid toward your deductible this year")} name="met" type="number" inputMode="decimal" min={0} step="0.01" defaultValue={search.met} optional={t("optional")} hint={t("In dollars. Your insurer's website or app shows this.")} />
              <Input label={t("Paid in total this year")} name="spent" type="number" inputMode="decimal" min={0} step="0.01" defaultValue={search.spent} optional={t("optional")} hint={t("Your deductible, visits and shares together.")} />
            </Pair>
          )}
          <button className="btn btn-primary justify-self-start">{t("Show the price")}</button>
        </AutoSubmit>
      </Card>
      {s && (
        <Card title={t(s.service_name)} action={e && <Badge tone={e.in_network ? "good" : "warn"}>{e.in_network ? t("In your network") : t("Outside your network")}</Badge>}>
          <p className="text-muted">{t("You would pay about")}</p>
          <p className="num text-4xl font-bold">{$(you)}</p>
          {covered && (
            <div className="my-5" aria-hidden>
              <div className="flex h-4 gap-0.5 overflow-hidden rounded"><span className="bg-[var(--s1)]" style={{ width: `${share}%` }} /><span className="flex-1 bg-line" /></div>
              <div className="mt-1 flex justify-between text-sm"><span>{t("You")} {share}%</span><span>{t("Insurance")} {100 - share}%</span></div>
            </div>
          )}
          {why && <div className="mt-4"><Note tone={e && !covered ? "warn" : "info"}>{why}</Note></div>}
          {covered && (
            <>
              <h3 className="mt-6 font-bold">{t("How we worked it out")}</h3>
              <dl className="mt-1">{steps.map(([k, v]) => <div key={k} className="flex justify-between gap-4 border-b border-line py-2"><dt>{k}</dt><dd className="num font-semibold">{$(v)}</dd></div>)}</dl>
              <h3 className="mt-6 font-bold">{t("Your plan this year")}</h3>
              <div className="mt-2 grid gap-4 sm:grid-cols-2">
                <Progress label={t("Yearly deductible")} none={t("Your plan has no deductible.")} done={met} of={e.deductible} t={t} lang={lang} />
                <Progress label={t("Yearly limit on what you pay")} none={t("Your plan has no yearly limit.")} done={spent} of={e.yearly_limit} t={t} lang={lang} />
              </div>
            </>
          )}
          <div className="mt-5 grid gap-2 text-sm text-muted">
            {covered && <p>{t("Payments outside your network are counted separately. Both amounts start again on January 1.")}</p>}
            {covered && e.in_network && !e.is_emergency && outside && <p>{t("At a hospital outside your network, the same care would cost you about {amount}.", { amount: $(outside.you_pay) })}</p>}
            {covered && !e.has_contract && <p>{t("We have no exact contract price for this, so we used a typical one.")}</p>}
            <p>{e && `${t("This is an estimate. The real bill depends on the care you get.")} `}{t("All prices here are made up.")}</p>
          </div>
        </Card>
      )}
    </Stack>
  );
}

function Progress({ label, none, done, of, t, lang }: { label: string; none: string; done: number; of: number | null; t: T; lang: Lang }) {
  const paid = Math.min(done, of ?? 0);
  return (
    <div>
      <p className="text-sm text-muted">{label}</p>
      {!of ? <p className="font-semibold">{none}</p> : (
        <>
          <p className="font-semibold">{t("{paid} paid of {total}", { paid: money(paid, lang), total: money(of, lang) })}</p>
          <div className="mt-1 h-2 overflow-hidden rounded bg-line" aria-hidden><div className="h-full rounded bg-[var(--s1)]" style={{ width: `${(paid / of) * 100}%` }} /></div>
        </>
      )}
    </div>
  );
}
