import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { q, tx } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { dayTime } from "@/lib/format";
import { Area, Card, Hidden, Input, PageHead, Select, Stack } from "@/components/ui";
import { ActionForm, FormDialog } from "@/components/client";
import { sendMessage } from "@/actions/portal";

export const metadata: Metadata = { title: "Messages" };

export default async function Messages() {
  const me = await patient();
  const { t, lang } = await getT();
  const rows = await q("SELECT m.*, v.provider_name, v.specialty FROM patient_messages m JOIN v_provider v USING (provider_id) WHERE patient_id = $1 ORDER BY sent_at, message_id", [me.patientId]);
  await tx({ account: me.accountId }, (c) => c.query("UPDATE patient_messages SET read_at = localtimestamp WHERE patient_id = $1 AND sent_by = 'Provider' AND read_at IS NULL", [me.patientId]));
  const providers = await q("SELECT provider_id, provider_name, specialty FROM v_provider WHERE is_active ORDER BY provider_name");
  const threads = [...Map.groupBy(rows, (r) => r.provider_id as number).values()].reverse();
  return (
    <>
      <PageHead title={t("Messages")} sub={t("For questions that can wait. In an emergency, call 911.")}>
        <FormDialog tone="primary" open={t("New message")} title={t("New message")} action={sendMessage} submit={t("Send")} closeLabel={t("Close")}>
          <Select label={t("Doctor")} name="provider" required placeholder={t("Choose a doctor")} options={providers.map((p) => ({ value: p.provider_id, label: `${p.provider_name}, ${t(p.specialty)}` }))} />
          <Input label={t("Subject")} name="subject" required maxLength={150} /><Area label={t("Message")} name="body" required maxLength={3000} />
        </FormDialog>
      </PageHead>
      <Stack>
        {!threads.length && <Card><p className="text-muted">{t("You have no messages yet.")}</p></Card>}
        {threads.map((m) => (
          <Card key={m[0].provider_id} title={`${m[0].provider_name}, ${t(m[0].specialty)}`}>
            <ol className="mb-4 grid gap-3">
              {m.map((x) => (
                <li key={x.message_id} className={`max-w-[85%] rounded-xl px-4 py-3 ${x.sent_by === "Patient" ? "justify-self-end bg-primary-soft" : "justify-self-start bg-info-soft"}`}>
                  <p className="text-sm text-muted">{x.sent_by === "Patient" ? (x.written_by ?? (me.caring ? me.name : t("You"))) : x.provider_name}, {dayTime(x.sent_at, lang)}</p>{x.subject && <p className="font-semibold">{x.subject}</p>}<p className="whitespace-pre-line break-words">{x.body}</p>
                </li>))}
            </ol>
            <ActionForm action={sendMessage} submit={t("Send")} busy={t("Sending…")}><Hidden name="provider" value={m[0].provider_id} /><Hidden name="subject" value={m[m.length - 1].subject ?? ""} /><Area id={`r${m[0].provider_id}`} rows={2} label={t("Reply")} name="body" required maxLength={3000} /></ActionForm>
          </Card>
        ))}
      </Stack>
    </>
  );
}
