import type { Metadata } from "next";
import Link from "next/link";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day, longDay, time, today } from "@/lib/format";
import { Area, Badge, Card, Hidden, Note, PageHead, Stack, Status, Table } from "@/components/ui";
import { ActionForm, FormDialog } from "@/components/client";
import { cancelVisit, checkInOnline } from "@/actions/portal";

export const metadata: Metadata = { title: "Appointments" };

export default async function Appointments({ searchParams }: { searchParams: Promise<{ booked?: string }> }) {
  const me = await patient();
  const { t, lang } = await getT();
  const { booked } = await searchParams;
  const rows = await q(
    `SELECT a.*, (SELECT state FROM v_video x WHERE x.appointment_id = a.appointment_id) AS video, v.provider_name, v.specialty, d.department_name, a.appt_datetime > localtimestamp AS ahead, EXISTS (SELECT 1 FROM check_ins c WHERE c.appointment_id = a.appointment_id) AS checked_in
     FROM appointments a JOIN v_provider v USING (provider_id) LEFT JOIN departments d ON d.department_id = a.department_id WHERE a.patient_id = $1 ORDER BY appt_datetime`, [me.patientId]);
  const up = rows.filter((r) => r.video === "Live" || (r.status === "Scheduled" && r.appt_datetime >= today()));
  const past = rows.filter((r) => !up.includes(r)).reverse();
  return (
    <>
      <PageHead title={t("Appointments")}><Link href="/portal/appointments/new" className="btn btn-primary">{t("Book an appointment")}</Link></PageHead>
      <Stack>
        {booked && <Note tone="good"><strong>{t("Your appointment is booked.")}</strong></Note>}
        <Card title={t("Coming up")} flush>
          <Table caption={t("Coming up")} head={[t("When"), t("With"), t("Where"), ""]} empty={t("You have no upcoming appointments.")}
            rows={up.map((a) => [
              <><span className="font-semibold">{longDay(a.appt_datetime, lang)}</span><br />{time(a.appt_datetime, lang)}, {t("{n} minutes", { n: a.duration_minutes })}</>,
              <>{a.provider_name}<br /><span className="text-sm text-muted">{t(a.specialty)}</span></>, a.video ? <Badge key="v">{t("By video")}</Badge> : t(a.department_name ?? ""),
              <div key="a" className="flex flex-wrap gap-2">
                {a.video && <Link className="btn btn-primary btn-sm" href={`/portal/video/${a.appointment_id}`}>{t("Open the video visit")}</Link>}
                {!a.video && a.appt_datetime.slice(0, 10) === today() && !a.checked_in && <FormDialog small tone="primary" open={t("Check in")} title={t("Check in")} action={checkInOnline} submit={t("Check in")} closeLabel={t("Close")}><Hidden name="id" value={a.appointment_id} /><Area optional={t("optional")} label={t("Is there anything you want us to know first?")} name="symptoms" /></FormDialog>}
                {a.checked_in && !a.video ? <Badge tone="good">{t("Checked in")}</Badge> : a.ahead && a.status === "Scheduled" && <ActionForm inline tone="bad" action={cancelVisit} submit={t("Cancel")} confirm={t("Cancel this visit?")}><Hidden name="id" value={a.appointment_id} /></ActionForm>}
              </div>])} />
        </Card>
        <Card title={t("Past appointments")} flush>
          <Table caption={t("Past appointments")} head={[t("When"), t("With"), t("Where"), t("Status")]} empty={t("Nothing here yet.")}
            rows={past.map((a) => [`${day(a.appt_datetime, lang)}, ${time(a.appt_datetime, lang)}`, a.provider_name, t(a.department_name ?? ""), <Status key="s" value={a.status} label={t(a.status)} />])} />
        </Card>
      </Stack>
    </>
  );
}
