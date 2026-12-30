import Link from "next/link";
import { notFound } from "next/navigation";
import { staff } from "@/lib/auth";
import { one } from "@/lib/db";
import { dayTime, time } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { endVideo, startVideo } from "@/actions/hospital";
import { ActionForm } from "@/components/client";
import { Card, Hidden, Note, PageHead, Stack } from "@/components/ui";
import { VideoStage } from "@/components/video-stage";
import { Refresh } from "@/components/video-client";

export const metadata = { title: "Video visit" };
export default async function Video({ params }: { params: Promise<{ id: string }> }) {
  const me = await staff("view_appointments");
  const { t } = await getT();
  const { id } = await params;
  if (!/^\d{1,9}$/.test(id)) notFound();
  const v = await one(`SELECT x.*, p.first_name || ' ' || p.last_name AS patient, p.mrn, d.provider_name, extract(epoch FROM localtimestamp - x.started_at)::int AS seconds,
      (SELECT encounter_id FROM encounters e JOIN check_ins c USING (checkin_id) WHERE c.appointment_id = x.appointment_id AND e.deleted_at IS NULL LIMIT 1) AS encounter_id
    FROM v_video x JOIN patients p USING (patient_id) JOIN v_provider d USING (provider_id) WHERE appointment_id = $1`, [id]);
  if (!v) notFound();
  const mine = me.providerId === v.provider_id && me.perms.has("create_encounters");
  const chart = v.encounter_id && me.perms.has("view_encounters") ? <Link key="c" className="btn btn-plain" href={`/staff/visits/${v.encounter_id}`} target={v.state === "Live" ? "_blank" : undefined}>{v.state === "Live" ? "Open the visit notes in a new tab" : "Open the visit notes"}</Link> : null;
  const hid = <Hidden name="id" value={id} />;
  return (
    <>
      <PageHead title="Video visit" sub={`${v.patient}, ${v.mrn}. ${dayTime(v.appt_datetime)} with ${v.provider_name}`}>{me.perms.has("view_patients") && <Link className="btn btn-plain" href={`/staff/patients/${v.patient_id}`}>Open chart</Link>}</PageHead>
      <Stack>
        {v.state === "Ready" && <Card title="The patient is not here yet"><p>{v.patient} has not entered the waiting room. This page updates by itself.</p></Card>}
        {v.state === "Waiting" && <Card title="The patient is waiting"><p className="mb-4">{v.patient} has been in the waiting room since {time(v.joined_at)}.</p>{mine ? <ActionForm action={startVideo} submit="Start the visit" busy="Starting…">{hid}</ActionForm> : <Note>Only {v.provider_name} can start this visit.</Note>}</Card>}
        {v.state === "Live" && (mine ? <VideoStage other={v.patient} self={me.name} seconds={v.seconds} t={t}>{chart}<ActionForm inline tone="bad" action={endVideo} submit="End the visit" confirm="End this visit?" busy="Ending…">{hid}</ActionForm></VideoStage> : <Card title="The visit is running"><p>{v.provider_name} and {v.patient} are talking now.</p></Card>)}
        {v.state === "Ended" && <Card title="The visit has ended"><p className="mb-4">It ran from {time(v.started_at)} to {time(v.ended_at)}. Write the note and close the visit in the chart.</p>{chart}</Card>}
        {v.state === "Off" && <Note>This appointment was cancelled or has already taken place.</Note>}
        {["Ready", "Waiting", "Live"].includes(v.state) && <Refresh again="Check again" />}
      </Stack>
    </>
  );
}
