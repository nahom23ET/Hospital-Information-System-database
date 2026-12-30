import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { day } from "@/lib/format";
import { Card, Facts, Hidden, Input, PageHead, Pair, Select, Stack, Table } from "@/components/ui";
import { ActionForm, FormDialog } from "@/components/client";
import { endAccess, removeEmergency, saveContact, saveEmergency } from "@/actions/portal";

export const metadata: Metadata = { title: "My details" };

export default async function Profile() {
  const me = await patient();
  const { t, lang } = await getT();
  const [p, a, contacts, plans, access] = await Promise.all([
    one("SELECT * FROM patients WHERE patient_id = $1", [me.patientId]),
    one("SELECT * FROM patient_addresses WHERE patient_id = $1 ORDER BY is_primary DESC NULLS LAST, 1 LIMIT 1", [me.patientId]),
    q("SELECT * FROM patient_emergency_contacts WHERE patient_id = $1 ORDER BY is_primary DESC, 1", [me.patientId]),
    q("SELECT pi.*, i.payer_name, i.plan_name FROM patient_insurance pi JOIN insurance_plans i USING (insurance_id) WHERE patient_id = $1 AND deleted_at IS NULL", [me.patientId]),
    q("SELECT * FROM v_live_proxy WHERE patient_id = $1 ORDER BY granted_at", [me.patientId]),
  ]);
  return (
    <>
      <PageHead title={me.caring ? t("Details") : t("My details")} />
      <Stack>
        <Card title={t("About you")}><Facts cols={3} items={[[t("Name"), `${p!.first_name} ${p!.last_name}`], [t("Date of birth"), day(p!.dob, lang)], [t("Record number"), p!.mrn]]} /></Card>
        <Card title={t("How we reach you")}>
          <ActionForm action={saveContact} submit={t("Save changes")} busy={t("Saving…")} key={p!.updated_at}>
            <Pair><Input optional={t("optional")} label={t("Name you like to be called")} name="preferred" defaultValue={p!.preferred_name ?? ""} maxLength={100} /><Input optional={t("optional")} label={t("Pronouns")} name="pronouns" defaultValue={p!.pronouns ?? ""} maxLength={50} /></Pair>
            <Pair><Input label={t("Phone")} name="phone" type="tel" autoComplete="tel" required defaultValue={p!.phone ?? ""} /><Select label={t("Preferred language")} name="language" required defaultValue={["Spanish", "French"].includes(p!.preferred_language) ? p!.preferred_language : "English"} options={[{ value: "English", label: "English" }, { value: "Spanish", label: "Español" }, { value: "French", label: "Français" }]} /></Pair>
            <Pair><Input optional={t("optional")} label={t("Street address")} name="line1" autoComplete="address-line1" defaultValue={a?.line1 ?? ""} /><Input optional={t("optional")} label={t("Apartment")} name="line2" autoComplete="address-line2" defaultValue={a?.line2 ?? ""} /></Pair>
            <div className="grid gap-4 sm:grid-cols-3"><Input optional={t("optional")} label={t("City")} name="city" defaultValue={a?.city ?? ""} /><Input optional={t("optional")} label={t("State")} name="state" defaultValue={a?.state ?? ""} /><Input optional={t("optional")} label={t("ZIP code")} name="postal" defaultValue={a?.postal_code ?? ""} /></div>
          </ActionForm>
        </Card>
        <Card title={t("Emergency contacts")} flush action={<FormDialog small open={t("Add a contact")} title={t("Add a contact")} action={saveEmergency} submit={t("Add")} closeLabel={t("Close")}><Input label={t("Name")} name="name" required /><Input optional={t("optional")} label={t("Relationship")} name="relationship" /><Input label={t("Phone")} name="phone" type="tel" required /></FormDialog>}>
          <Table caption={t("Emergency contacts")} head={[t("Name"), t("Relationship"), t("Phone"), ""]} empty={t("No contacts yet.")} rows={contacts.map((c) => [<strong key="n">{c.contact_name}</strong>, c.relationship_to_patient, c.phone, <ActionForm key="r" inline tone="bad" action={removeEmergency} submit={t("Remove")} confirm={t("Remove this contact?")}><Hidden name="id" value={c.contact_id} /></ActionForm>])} />
        </Card>
        <Card title={t("Who else can see this record")} flush>
          <Table caption={t("Who else can see this record")} head={[t("Name"), t("Relationship"), t("Since"), ""]} empty={t("Nobody else. To let someone help you, ask the front desk.")}
            rows={access.map((x) => [<strong key="n">{x.caregiver_name}</strong>, t(x.relationship), day(x.granted_at, lang), !me.caring && <ActionForm key="e" inline tone="bad" action={endAccess} submit={t("Stop access")} confirm={t("Stop this person's access?")}><Hidden name="id" value={x.proxy_id} /></ActionForm>])} />
          {access.some((x) => x.relationship === "Parent") && <p className="px-4 pb-4 text-sm text-muted">{t("A parent's access stops by itself on the 18th birthday.")}</p>}
        </Card>
        <Card title={t("Insurance")} flush><Table caption={t("Insurance")} head={[t("Company"), t("Plan"), t("Policy number")]} empty={t("Nothing recorded.")} rows={plans.map((i) => [i.payer_name, i.plan_name, i.policy_number])} /></Card>
      </Stack>
    </>
  );
}
