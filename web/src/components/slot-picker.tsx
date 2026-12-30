import { addDays, isDate, longDay, time, today } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import type { Result } from "@/lib/action";
import type { Row } from "@/lib/db";
import { openDays } from "@/lib/slots";
import { ActionForm, AutoSubmit } from "./client";
import { Card, Empty, Hidden, Input, Pair, Select, Stack } from "./ui";

/** Step 1 is a doctor and a start date. Step 2 is one of the open times. Staff also pick the patient. */
export async function SlotPicker({ providers, search, action, t, lang, patients }: {
  providers: Row[]; search: { provider?: string; from?: string; patient?: string }; action: (p: Result, fd: FormData) => Promise<Result>; t: T; lang: Lang; patients?: Row[];
}) {
  const chosen = providers.find((p) => String(p.provider_id) === search.provider);
  const from = isDate(search.from) ? search.from : today();
  const days = chosen ? await openDays(chosen.provider_id, from) : [];
  const ready = chosen && (!patients || search.patient);
  return (
    <Stack>
      <Card title={t("1. Who and when")}>
        <AutoSubmit className="grid gap-4">
          {patients && <Select label="Patient" name="patient" required placeholder="Choose a patient" defaultValue={search.patient ?? ""} key={`p${search.patient}`} options={patients.map((p) => ({ value: p.patient_id, label: `${p.last_name}, ${p.first_name} (${p.mrn})` }))} />}
          <Pair>
            <Select label={t("Doctor")} name="provider" required placeholder={t("Choose a doctor")} defaultValue={search.provider ?? ""} options={providers.map((p) => ({ value: p.provider_id, label: `${p.provider_name}, ${p.specialty}` }))} />
            <Input label={t("From this date")} name="from" type="date" required min={today()} defaultValue={from} />
          </Pair>
          <button className="btn btn-plain justify-self-start">{t("Show open times")}</button>
        </AutoSubmit>
      </Card>
      {ready && (
        <Card title={t("2. Choose a time")}>
          {days.length ? (
            <ActionForm action={action} submit={t("Book this time")} busy={t("Booking…")}>
              <Hidden name="provider" value={chosen.provider_id} />
              {patients && <Hidden name="patient" value={search.patient!} />}
              {days.map((d) => (
                <fieldset key={d.date}>
                  <legend className="mb-2 font-semibold">{longDay(d.date, lang)}</legend>
                  <div className="flex flex-wrap gap-2">
                    {d.times.map((s) => <label key={s} className="btn btn-plain btn-sm num has-checked:border-primary has-checked:bg-primary has-checked:text-primary-ink has-focus-visible:outline-3 has-focus-visible:outline-primary"><input type="radio" className="sr-only" name="at" value={s} required />{time(s, lang)}</label>)}
                  </div>
                </fieldset>
              ))}
            </ActionForm>
          ) : <Empty>{t("No open times in the next weeks. Try another doctor.")}</Empty>}
          {days.length > 0 && <p className="mt-4"><a className="link" href={`?${new URLSearchParams({ ...(patients ? { patient: search.patient! } : {}), provider: String(chosen.provider_id), from: addDays(days[days.length - 1].date, 1) })}`}>{t("Show later dates")}</a></p>}
        </Card>
      )}
    </Stack>
  );
}
