import { addDays, isDate, longDay, time, today } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import type { Result } from "@/lib/action";
import type { Row } from "@/lib/db";
import { openDays } from "@/lib/slots";
import { ActionForm, AutoSubmit } from "./client";
import { DoctorPicker } from "./doctor-picker";
import { Card, Empty, Hidden, Input, Pair, Select, Stack } from "./ui";

/** Step 1 is a department, a doctor in it and a start date. Step 2 is one of the open times. Staff also pick the patient. */
export async function SlotPicker({ providers, search, action, t, lang, patients }: {
  providers: Row[]; search: { department?: string; provider?: string; from?: string; patient?: string }; action: (p: Result, fd: FormData) => Promise<Result>; t: T; lang: Lang; patients?: Row[];
}) {
  const chosen = providers.find((p) => String(p.provider_id) === search.provider);
  const doctors = providers.map((p) => ({ id: p.provider_id, name: `${p.provider_name}, ${p.specialty}`, department: t(p.department_name) })).sort((a, b) => a.department.localeCompare(b.department, lang) || a.name.localeCompare(b.name, lang));
  const department = doctors.some((d) => d.department === search.department) ? search.department! : "";
  const from = isDate(search.from) ? search.from : today();
  const days = chosen ? await openDays(chosen.provider_id, from) : [];
  const ready = chosen && (!patients || search.patient);
  return (
    <Stack>
      <Card title={t("1. Who and when")}>
        <AutoSubmit className="grid gap-4">
          {patients && <Select label="Patient" name="patient" required placeholder="Choose a patient" defaultValue={search.patient ?? ""} key={`p${search.patient}`} options={patients.map((p) => ({ value: p.patient_id, label: `${p.last_name}, ${p.first_name} (${p.mrn})` }))} />}
          <Pair>
            <DoctorPicker key={`${department}-${chosen?.provider_id}`} doctors={doctors} department={department} provider={chosen ? String(chosen.provider_id) : ""}
              t={{ department: t("Department"), all: t("All departments"), doctor: t("Doctor"), choose: t("Choose a doctor") }} />
          </Pair>
          <Pair>
            <Input label={t("From this date")} name="from" type="date" required min={today()} defaultValue={from} />
          </Pair>
          <button className="btn btn-plain justify-self-start">{t("Show open times")}</button>
        </AutoSubmit>
      </Card>
      {ready && (
        <Card title={t("2. Choose a time")}>
          <p className="mb-4"><strong>{chosen.provider_name}</strong>, {chosen.specialty}<br /><span className="text-muted">{t(chosen.department_name)}</span></p>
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
          {days.length > 0 && <p className="mt-4"><a className="link" href={`?${new URLSearchParams({ ...(patients ? { patient: search.patient! } : {}), ...(department ? { department } : {}), provider: String(chosen.provider_id), from: addDays(days[days.length - 1].date, 1) })}`}>{t("Show later dates")}</a></p>}
        </Card>
      )}
    </Stack>
  );
}
