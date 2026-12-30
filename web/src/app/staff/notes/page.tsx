import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { signNote } from "@/actions/care";
import { ActionForm } from "@/components/client";
import { Card, Empty, Hidden, PageHead, Stack, Status } from "@/components/ui";

export const metadata = { title: "Notes" };
export default async function Notes() {
  const me = await staff("sign_clinical_notes");
  const { t } = await getT();
  const rows = await q("SELECT n.*, nt.note_type_name, p.patient_id, p.first_name, p.last_name, p.mrn, v.provider_name FROM clinical_notes n LEFT JOIN note_types nt USING (note_type_id) JOIN encounters e USING (encounter_id) JOIN patients p USING (patient_id) LEFT JOIN v_provider v ON v.provider_id = n.provider_id WHERE ($1::int IS NULL OR n.provider_id = $1) ORDER BY (n.note_status = 'Draft') DESC, n.created_at DESC LIMIT 60", [me.providerId]);
  const show = (list: typeof rows) => list.map((n) => <Card key={n.note_id} title={<>{n.first_name} {n.last_name} <span className="font-normal text-muted">{n.mrn}</span></>} action={<Status value={n.note_status} />}><p className="text-sm text-muted">{n.note_title ?? n.note_type_name}. {n.provider_name}, {dayTime(n.created_at)}. <Link className="link" href={`/staff/visits/${n.encounter_id}`}>Open visit</Link></p><p className="my-2 max-w-prose whitespace-pre-line">{n.note_text}</p>{n.note_status === "Draft" && n.provider_id === me.providerId && <ActionForm inline action={signNote} submit="Sign"><Hidden name="id" value={n.note_id} /></ActionForm>}</Card>);
  const drafts = rows.filter((n) => n.note_status === "Draft");
  return <><PageHead title={t("Notes")} sub={`${drafts.length} waiting for a signature`} /><Stack><h2 className="text-lg font-bold">To sign</h2>{drafts.length ? show(drafts) : <Card><Empty>Nothing to sign.</Empty></Card>}<h2 className="text-lg font-bold">Signed</h2>{show(rows.filter((n) => n.note_status !== "Draft"))}</Stack></>;
}
