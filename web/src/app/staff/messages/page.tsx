import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { patients, type Search } from "@/lib/options";
import { replyToPatient } from "@/actions/care";
import { ActionForm, FormDialog } from "@/components/client";
import { Area, Badge, Card, Empty, Hidden, Input, PageHead, Select } from "@/components/ui";

export const metadata = { title: "Messages" };
export default async function Messages({ searchParams }: { searchParams: Search }) {
  const me = await staff("send_patient_messages");
  const { t } = await getT();
  const sp = await searchParams;
  // Doctors see their own conversations. Other care staff help with all of them.
  const threads = await q(
    `SELECT DISTINCT ON (m.patient_id, m.provider_id) m.*, p.first_name, p.last_name, p.mrn, v.provider_name, (SELECT count(*) FROM patient_messages x WHERE x.patient_id = m.patient_id AND x.provider_id = m.provider_id AND x.sent_by = 'Patient' AND x.read_at IS NULL) AS unread
     FROM patient_messages m JOIN patients p USING (patient_id) JOIN v_provider v USING (provider_id) WHERE ($1::int IS NULL OR m.provider_id = $1) ORDER BY m.patient_id, m.provider_id, m.sent_at DESC`, [me.providerId]);
  threads.sort((a, b) => (b.unread > 0 ? 1 : 0) - (a.unread > 0 ? 1 : 0) || b.sent_at.localeCompare(a.sent_at));
  const at = threads.find((x) => `${x.patient_id}-${x.provider_id}` === sp.with);
  const msgs = at ? await q("SELECT * FROM patient_messages WHERE patient_id = $1 AND provider_id = $2 ORDER BY sent_at", [at.patient_id, at.provider_id]) : [];
  return (
    <><PageHead title={t("Messages")} sub="A conversation counts as read once someone answers.">{me.providerId && <FormDialog tone="primary" open="New message" title="Write to a patient" action={replyToPatient} submit="Send"><Hidden name="provider" value={me.providerId} /><Select label="Patient" name="patient" required placeholder="Choose a patient" options={await patients()} /><Input label="Subject" name="subject" maxLength={150} /><Area label="Message" name="body" required /></FormDialog>}</PageHead>
      <div className="grid items-start gap-5 lg:grid-cols-[20rem_1fr]">
        <Card title="Conversations" flush>{threads.length ? <ul className="divide-y divide-line">{threads.map((x) => { const key = `${x.patient_id}-${x.provider_id}`; return <li key={key}><Link href={`?with=${key}`} aria-current={sp.with === key ? "true" : undefined} className="block px-4 py-3 hover:bg-info-soft aria-current:bg-primary-soft"><span className="flex items-center justify-between gap-2"><strong>{x.first_name} {x.last_name}</strong>{x.unread > 0 && <Badge tone="main">{x.unread} new</Badge>}</span><span className="block truncate text-sm">{x.subject ?? x.body}</span><span className="block text-sm text-muted">{dayTime(x.sent_at)}{!me.providerId && `, to ${x.provider_name}`}</span></Link></li>; })}</ul> : <Empty>No messages yet.</Empty>}</Card>
        {at ? <Card title={<>{at.first_name} {at.last_name} <span className="font-normal text-muted">{at.mrn}</span></>} action={me.perms.has("view_patients") && <Link className="btn btn-plain btn-sm" href={`/staff/patients/${at.patient_id}`}>Open chart</Link>}>
          <ol className="mb-5 grid gap-3">{msgs.map((m) => <li key={m.message_id} className={`max-w-[85%] rounded-lg px-4 py-3 ${m.sent_by === "Provider" ? "justify-self-end bg-primary-soft" : "justify-self-start bg-info-soft"}`}><p className="text-sm text-muted">{m.sent_by === "Provider" ? at.provider_name : m.written_by ?? at.first_name}, {dayTime(m.sent_at)}</p>{m.subject && <p className="font-semibold">{m.subject}</p>}<p className="whitespace-pre-line break-words">{m.body}</p></li>)}</ol>
          <ActionForm action={replyToPatient} submit="Send reply" busy="Sending…"><Hidden name="patient" value={at.patient_id} /><Hidden name="provider" value={at.provider_id} /><Area label="Your reply" name="body" required maxLength={3000} /></ActionForm>
        </Card> : <Card><Empty>Choose a conversation.</Empty></Card>}
      </div></>
  );
}
