import Link from "next/link";
import { patient } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { age, day, frequency, longDay, money, time, today } from "@/lib/format";
import { ResultTrend } from "@/components/result-trend";
import { Badge, Card, Facts, Hidden, PageHead, Stack, Stat, Status, Area } from "@/components/ui";
import { Refresh } from "@/components/video-client";
import { readings } from "@/components/vitals";
import { FormDialog } from "@/components/client";
import { checkInOnline } from "@/actions/portal";

export default async function PortalHome() {
  const me = await patient();
  const { t, lang } = await getT();
  const [next, bills, labs, meds, msgs, here] = await Promise.all([
    one(`SELECT a.*, (SELECT state FROM v_video x WHERE x.appointment_id = a.appointment_id) AS video, v.provider_name, v.specialty, d.department_name, EXISTS (SELECT 1 FROM check_ins c WHERE c.appointment_id = a.appointment_id) AS checked_in
         FROM appointments a JOIN v_provider v USING (provider_id) LEFT JOIN departments d ON d.department_id = a.department_id
         WHERE a.patient_id = $1 AND a.status = 'Scheduled' AND a.appt_datetime >= current_date ORDER BY appt_datetime LIMIT 1`, [me.patientId]),
    one("SELECT coalesce(sum(patient_owes), 0) AS owes, count(*) FILTER (WHERE patient_owes > 0) AS n FROM v_claim_balance WHERE patient_id = $1", [me.patientId]),
    q(`SELECT r.lab_result_id, r.lab_test_id, lt.test_name, lt.unit, lt.reference_range, r.result_value, r.flag, r.result_datetime FROM lab_results r JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) JOIN lab_tests lt USING (lab_test_id)
       WHERE e.patient_id = $1 ORDER BY r.result_datetime DESC, 1`, [me.patientId]),
    q("SELECT p.prescription_id, m.med_name, m.strength, p.dose, p.frequency FROM prescriptions p JOIN medications m USING (medication_id) WHERE p.patient_id = $1 AND p.status = 'Active' AND (p.end_date IS NULL OR p.end_date >= current_date) ORDER BY 1 DESC LIMIT 5", [me.patientId]),
    one("SELECT count(*) AS n FROM patient_messages WHERE patient_id = $1 AND sent_by = 'Provider' AND read_at IS NULL", [me.patientId]),
    one(`SELECT w.stage, d.department_name, pr.provider_name, to_jsonb(v.*) AS vitals, p.dob FROM v_waiting_room w JOIN patients p USING (patient_id) LEFT JOIN departments d USING (department_id) LEFT JOIN v_provider pr ON pr.provider_id = w.provider_id
         LEFT JOIN LATERAL (SELECT * FROM vital_signs WHERE checkin_id = w.checkin_id ORDER BY vital_id DESC LIMIT 1) v ON true WHERE w.patient_id = $1 AND w.stage <> 'Done' ORDER BY w.checkin_time DESC LIMIT 1`, [me.patientId]),
  ]);
  const isToday = next?.appt_datetime.slice(0, 10) === today();
  return (
    <>
      <PageHead title={me.caring ? t("{name}'s health", { name: me.name.split(" ")[0] }) : t("Hello, {name}", { name: me.name.split(" ")[0] })} sub={longDay(today(), lang)}>
        <Link href="/portal/appointments/new" className="btn btn-primary">{t("Book an appointment")}</Link>
      </PageHead>
      <Stack>
        {here && (
          <Card title={me.caring ? t("Today's visit") : t("Your visit today")}>
            <ol className="grid gap-2 sm:grid-cols-3">{([["Nurse", t("A nurse takes the vital signs")], ["Ready", t("Waiting for the doctor")], ["With doctor", t("With the doctor")]] as const).map(([k, label], i, all) => {
              const now = all.findIndex(([x]) => x === here.stage), state = i < now ? t("Done") : i === now ? t("Now") : t("Next");
              return <li key={k} aria-current={i === now ? "step" : undefined} className={`rounded-lg border px-4 py-3 ${i === now ? "border-primary bg-primary-soft" : "border-line"}`}><span className="block text-sm text-muted">{state}</span><span className="font-semibold">{label}</span></li>;
            })}</ol>
            <p className="mt-3">{[t(here.department_name ?? ""), here.provider_name].filter(Boolean).join(", ")}</p>
            {here.vitals && <div className="mt-4"><h3 className="mb-2 font-bold">{t("Measurements")}</h3><Facts cols={3} items={readings(here.vitals, age(here.dob), { bp: t("Blood pressure"), hr: t("Heart rate"), rr: t("Breathing"), temp: t("Temperature"), o2: t("Oxygen"), kg: t("Weight"), Low: t("Low"), High: t("High") })} /></div>}
            <p className="mt-4 text-sm text-muted">{t("If you feel worse while you wait, tell the staff right away.")}</p>
            <Refresh every={20} again={t("Check again")} />
          </Card>
        )}
        {next ? (
          <section className="rounded-xl bg-primary p-5 text-primary-ink" aria-labelledby="next">
            <h2 id="next" className="font-semibold">{next.video && !me.caring ? t("Your next appointment, by video") : me.caring ? t("Next appointment") : t("Your next appointment")}</h2>
            <p className="mt-1 text-2xl font-bold">{longDay(next.appt_datetime, lang)}, {time(next.appt_datetime, lang)}</p>
            <p className="mt-1">{next.provider_name}, {t(next.department_name ?? "")}</p>
            <div className="mt-4 flex flex-wrap items-center gap-2">
              {next.video && <Link href={`/portal/video/${next.appointment_id}`} className="btn btn-plain">{t("Open the video visit")}</Link>}
              {isToday && !next.video && !next.checked_in && (
                <FormDialog open={t("Check in now")} title={t("Check in")} action={checkInOnline} submit={t("Check in")} closeLabel={t("Close")}>
                  <Hidden name="id" value={next.appointment_id} /><Area optional={t("optional")} label={t("Is there anything you want us to know first?")} name="symptoms" />
                </FormDialog>
              )}
              {!next.video && next.checked_in && <Badge tone="good">{t("Checked in")}</Badge>}
              <Link href="/portal/appointments" className="btn btn-plain">{t("Change or cancel")}</Link>
            </div>
          </section>
        ) : <Card title={me.caring ? t("Next appointment") : t("Your next appointment")}><p>{t("You have no upcoming appointments.")}</p></Card>}
        <div className="grid gap-4 sm:grid-cols-2">
          <Stat label={t("You owe")} value={money(bills!.owes, lang)} href="/portal/bills" note={bills!.n ? t("{n} unpaid bills", { n: bills!.n }) : t("Nothing to pay right now")} />
          <Stat label={t("New messages")} value={msgs!.n} href="/portal/messages" note={t("From your care team")} />
        </div>
        <div className="grid gap-5 lg:grid-cols-2">
          <Card title={t("Latest test results")} action={<Link className="link" href="/portal/results">{t("See all")}</Link>}>
            {labs.length ? <ul className="grid gap-3">{labs.slice(0, 4).map((r) => (
              <li key={r.lab_result_id} className="relative flex items-start justify-between gap-3">
                <span><ResultTrend row={r} all={labs} t={t} lang={lang} /><span className="block text-sm text-muted">{day(r.result_datetime, lang)}</span></span>
                <span className="text-right"><span className="num block font-semibold">{r.result_value} <span className="font-normal text-muted">{r.unit}</span></span><Status value={r.flag} label={t(r.flag ?? "")} /></span>
              </li>))}</ul> : <p className="text-muted">{t("No test results yet.")}</p>}
          </Card>
          <Card title={me.caring ? t("Medications") : t("Your medications")} action={<Link className="link" href="/portal/medications">{t("See all")}</Link>}>
            {meds.length ? <ul className="grid gap-3">{meds.map((m) => <li key={m.prescription_id}><span className="font-semibold">{m.med_name} {m.strength}</span><span className="block text-sm text-muted">{m.dose}, {t(frequency(m.frequency))}</span></li>)}</ul> : <p className="text-muted">{t("No active prescriptions.")}</p>}
          </Card>
        </div>
      </Stack>
    </>
  );
}
