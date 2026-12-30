import type { Metadata } from "next";
import Link from "next/link";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day } from "@/lib/format";
import { Card, PageHead, Stack, Table } from "@/components/ui";

export const metadata: Metadata = { title: "Documents" };

export default async function Documents() {
  const me = await patient();
  const { t, lang } = await getT();
  const [visits, notes] = await Promise.all([
    q(`SELECT e.encounter_id, e.encounter_type, e.admit_datetime, e.status, v.provider_name, d.department_name FROM encounters e LEFT JOIN v_provider v ON v.provider_id = e.attending_provider_id LEFT JOIN departments d ON d.department_id = e.department_id
       WHERE e.patient_id = $1 AND e.deleted_at IS NULL ORDER BY e.admit_datetime DESC`, [me.patientId]),
    q(`SELECT n.note_id, n.note_title, nt.note_type_name, n.signed_at, n.created_at, n.note_text, v.provider_name FROM clinical_notes n JOIN encounters e USING (encounter_id) JOIN note_types nt USING (note_type_id) JOIN v_provider v USING (provider_id)
       WHERE e.patient_id = $1 AND n.note_status IN ('Signed', 'Final') ORDER BY n.created_at DESC`, [me.patientId]),
  ]);
  return (
    <>
      <PageHead title={t("Documents")} sub={t("Open a document to read, print or save it as a PDF.")} />
      <Stack>
        <Card title={t("Visit summaries")} flush>
          <Table caption={t("Visit summaries")} head={[t("Visit"), t("With"), t("Where"), ""]} rows={visits.map((v) => [<><strong>{day(v.admit_datetime, lang)}</strong><br />{t(v.encounter_type)}</>, v.provider_name, t(v.department_name ?? ""), <Link key="l" className="link" href={`/portal/documents/${v.encounter_id}`}>{t("Open summary")}<span className="sr-only"> {day(v.admit_datetime, lang)}</span></Link>])} empty={t("Nothing here yet.")} />
        </Card>
        <Card title={t("Notes from your care team")}>
          {notes.length ? <div className="grid divide-y divide-line">{notes.map((n) => (
            <details key={n.note_id} className="py-3 first:pt-0 last:pb-0"><summary className="cursor-pointer"><strong>{n.note_title ?? n.note_type_name}</strong> <span className="text-muted">{day(n.created_at, lang)}, {n.provider_name}</span></summary><p className="mt-2 max-w-prose whitespace-pre-line">{n.note_text}</p></details>))}</div> : <p className="text-muted">{t("Nothing here yet.")}</p>}
        </Card>
        <Card title={t("Other records")}><ul className="grid gap-2"><li><Link className="link" href="/portal/health">{t("Vaccines, allergies and conditions")}</Link></li><li><Link className="link" href="/portal/medications">{t("Medication list")}</Link></li><li><Link className="link" href="/portal/results">{t("Test results")}</Link></li><li><Link className="link" href="/portal/bills">{t("Bills and receipts")}</Link></li></ul></Card>
      </Stack>
    </>
  );
}
