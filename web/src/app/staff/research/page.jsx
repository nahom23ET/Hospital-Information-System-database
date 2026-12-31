import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { patients } from "@/lib/options";
import { enroll, withdraw } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Card, Facts, Hidden, Input, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Research" };
export default async function Research() {
  await staff("manage_research");
  const { t } = await getT();
  const [studies, people, options] = await Promise.all([q("SELECT s.*, v.provider_name FROM research_studies s LEFT JOIN v_provider v ON v.provider_id = s.principal_investigator_id ORDER BY (status = 'Recruiting') DESC, title"), q("SELECT n.*, p.first_name, p.last_name, p.mrn, (SELECT count(*) FROM study_visits x WHERE x.enrollment_id = n.enrollment_id AND completed_on IS NOT NULL) AS done, (SELECT count(*) FROM study_visits x WHERE x.enrollment_id = n.enrollment_id) AS visits FROM study_enrollments n JOIN patients p USING (patient_id) ORDER BY subject_code"), patients()]);
  return <><PageHead title={t("Research")} /><Stack>{studies.map((s) => { const list = people.filter((p) => p.study_id === s.study_id), active = list.filter((p) => p.status !== "Withdrawn").length; return <Card key={s.study_id} title={s.title} action={<><Status value={s.status} />{s.status === "Recruiting" && <FormDialog small tone="primary" open={<>Enroll<span className="sr-only"> in {s.title}</span></>} title="Enroll a patient" action={enroll} submit="Enroll"><Hidden name="study" value={s.study_id} /><Select label="Patient" name="patient" required placeholder="Choose" options={options} /><Input label="Study group" name="arm" maxLength={100} /><label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="consent" required className="size-5" />The patient agreed in writing</label></FormDialog>}</>}>
    <Facts cols={3} items={[["Protocol", s.protocol_number], ["Phase", s.phase], ["Lead", s.provider_name], ["Sponsor", s.sponsor], ["Ethics approval until", day(s.irb_expires_on)], ["Enrolled", `${active} of ${s.target_enrollment}`]]} />
    <div className="-mx-4 -mb-4 mt-4 border-t border-line"><Table caption={`Patients in ${s.title}`} empty="Nobody is enrolled yet." head={["Code", "Patient", "Group", "Visits done", "Status", ""]} rows={list.map((p) => [p.subject_code, `${p.first_name} ${p.last_name}, ${p.mrn}`, p.study_arm, `${p.done} of ${p.visits}`, <Status key="s" value={p.status} />, p.status === "Enrolled" && <FormDialog key="w" small open="Withdraw" title="Withdraw from the study" action={withdraw} submit="Withdraw" submitTone="bad"><Hidden name="id" value={p.enrollment_id} /><Input label="Reason" name="reason" required maxLength={255} /></FormDialog>])} /></div></Card>; })}</Stack></>;
}
