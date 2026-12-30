import { one, q } from "@/lib/db";
import { money } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import { AutoSubmit } from "./client";
import { Card, Facts, Pair, Stack } from "./ui";

/** Choose a service and an insurance plan to see the likely cost. Used on the public site and in the portal, where the patient's own plan is filled in. */
export async function PriceCheck({ search, own, t, lang }: { search: { service?: string; plan?: string }; own?: number; t: T; lang: Lang }) {
  const [services, plans] = await Promise.all([q("SELECT * FROM service_prices ORDER BY kind, price"), q("SELECT insurance_id, payer_name, plan_name FROM insurance_plans JOIN plan_benefits USING (insurance_id) ORDER BY payer_name, plan_name")]);
  const s = services.find((x) => x.code === search.service);
  const plan = plans.find((x) => String(x.insurance_id) === (search.plan ?? String(own ?? "")));
  const e = s && plan ? await one("SELECT * FROM estimate_price($1, $2)", [s.code, plan.insurance_id]) : undefined;
  const you = e ? e.you_pay : s?.price ?? 0, insurer = e ? e.agreed_price - e.you_pay : 0, share = e ? Math.round((you / e.agreed_price) * 100) : 100;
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
          <button className="btn btn-primary justify-self-start">{t("Show the price")}</button>
        </AutoSubmit>
      </Card>
      {s && (
        <Card title={t(s.service_name)}>
          <p className="text-muted">{t("You would pay about")}</p>
          <p className="num text-4xl font-bold">{money(you, lang)}</p>
          {e && (
            <div className="my-5" aria-hidden>
              <div className="flex h-4 gap-0.5 overflow-hidden rounded"><span className="bg-[var(--s1)]" style={{ width: `${share}%` }} /><span className="flex-1 bg-line" /></div>
              <div className="mt-1 flex justify-between text-sm"><span>{t("You")} {share}%</span><span>{t("Insurance")} {100 - share}%</span></div>
            </div>
          )}
          <div className={e ? "" : "mt-5"}><Facts cols={3} items={[[t("Full price"), money(s.price, lang)], ...(e ? [[t("Price agreed with your insurance"), money(e.agreed_price, lang)], [t("Your insurance pays"), money(insurer, lang)]] as [string, string][] : [])]} /></div>
          <p className="mt-5 text-sm text-muted">
            {!e ? t("This is the full price without insurance. You can pay a bill over 3, 6 or 12 months.")
              : e.kind === "Visits" ? t("Your plan has a fixed price of {amount} for a visit.", { amount: money(e.visit_copay, lang) }) : t("Your plan asks you to pay {n}% of the agreed price.", { n: e.patient_percent })}
            {e && !e.has_contract && ` ${t("We have no exact contract price for this, so we used a typical one.")}`}
            {e && ` ${t("The real bill can be higher if you have not met your yearly deductible.")}`}
            {" "}{t("All prices here are made up.")}
          </p>
        </Card>
      )}
    </Stack>
  );
}
