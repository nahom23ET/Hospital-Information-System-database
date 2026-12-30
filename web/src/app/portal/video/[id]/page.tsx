import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { patient } from "@/lib/auth";
import { one } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { longDay, time } from "@/lib/format";
import { moveVideo } from "@/actions/portal";
import { ActionForm } from "@/components/client";
import { Card, Hidden, Note, PageHead, Stack } from "@/components/ui";
import { VideoStage } from "@/components/video-stage";
import { Refresh, SoundTest } from "@/components/video-client";

export const metadata: Metadata = { title: "Video visit" };
export default async function Video({ params }: { params: Promise<{ id: string }> }) {
  const me = await patient();
  const { t, lang } = await getT();
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const v = await one("SELECT x.*, p.provider_name, p.specialty, extract(epoch FROM localtimestamp - x.started_at)::int AS seconds, ceil(extract(epoch FROM x.ended_at - x.started_at) / 60)::int AS took FROM v_video x JOIN v_provider p USING (provider_id) WHERE appointment_id = $1 AND patient_id = $2", [id, me.patientId]);
  if (!v) notFound();
  const step = (to: string, label: string, tone: "primary" | "plain" | "bad" = "primary", confirm?: string) => <ActionForm key={to} inline tone={tone} action={moveVideo} submit={label} confirm={confirm} busy="…"><Hidden name="id" value={id} /><Hidden name="step" value={to} /></ActionForm>;
  return (
    <>
      <PageHead title={t("Video visit")} sub={`${v.provider_name}, ${longDay(v.appt_datetime, lang)}, ${time(v.appt_datetime, lang)}`}><Link className="btn btn-plain" href="/portal/appointments">{t("Back")}</Link></PageHead>
      {v.state === "Ready" && (
        <Stack>
          <Card title={t("Get ready")}>
            <ul className="grid list-disc gap-2 pl-5"><li>{t("Find a quiet place with good light.")}</li><li>{t("Keep your medicine bottles and a list of questions near you.")}</li><li>{t("Have a pen and paper for notes.")}</li></ul>
            <div className="mt-4"><SoundTest label={t("Play a test sound")} /></div>
          </Card>
          <Card title={t("Waiting room")}>
            <p className="mb-4">{t("In a real hospital the room opens 15 minutes before your visit. In this demo it is always open.")}</p>
            {step("join", t("Enter the waiting room"))}
          </Card>
        </Stack>
      )}
      {v.state === "Waiting" && (
        <Stack>
          <section className="rounded-2xl bg-hero px-5 py-12 text-center text-white">
            <h2 className="text-2xl font-bold">{t("You are in the waiting room")}</h2>
            <p className="mx-auto mt-2 max-w-md text-white/90">{t("{name} can see that you are here. Keep this page open. The visit starts by itself.", { name: v.provider_name })}</p>
            <div className="mt-5 flex justify-center">{step("leave", t("Leave the waiting room"), "plain")}</div>
          </section>
          <Refresh again={t("Check again")} />
          <Card title={t("Trying the demo alone?")}><p className="mb-4">{t("Someone signed in as {name} can start this visit from the staff side. You can also start it yourself to see the rest.", { name: v.provider_name })}</p>{step("demo", t("Bring in the doctor"))}</Card>
        </Stack>
      )}
      {v.state === "Live" && <Stack><VideoStage other={v.provider_name} self={me.own.name} seconds={v.seconds} t={t}>{step("end", t("End the visit"), "bad", t("End this visit?"))}</VideoStage><Refresh again={t("Check again")} /></Stack>}
      {v.state === "Ended" && (
        <Card title={t("The visit has ended")}>
          <p>{t("You talked with {name} for {n} minutes.", { name: v.provider_name, n: Math.max(1, v.took) })}</p>
          <p className="mt-2">{t("Your doctor's notes and any new prescriptions show up here once they are signed.")}</p>
          <div className="mt-4 flex flex-wrap gap-2"><Link className="btn btn-primary" href="/portal/documents">{t("Documents")}</Link><Link className="btn btn-plain" href="/portal/messages">{t("Send a message")}</Link></div>
        </Card>
      )}
      {v.state === "Off" && <Note>{t("This visit was cancelled or has already taken place.")}</Note>}
    </>
  );
}
