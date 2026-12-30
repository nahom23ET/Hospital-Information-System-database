import type { Metadata } from "next";
import { patient } from "@/lib/auth";
import { one } from "@/lib/db";
import { getPrefs, getT } from "@/lib/i18n";
import { shellLabels } from "@/lib/labels";
import { Shell } from "@/components/shell";
import { ShownRecord } from "@/components/client";
import { RecordSwitch } from "@/components/record-switch";
import { Assistant } from "@/components/assistant";
import { assistantLabels } from "@/lib/assistant-labels";

export const metadata: Metadata = { title: { default: "Patient portal", template: "%s | Patient portal" } };

export default async function PortalLayout({ children }: { children: React.ReactNode }) {
  const me = await patient();
  const [{ t }, prefs] = [await getT(), await getPrefs()];
  const n = await one("SELECT count(*) AS n FROM patient_messages WHERE patient_id = $1 AND sent_by = 'Provider' AND read_at IS NULL", [me.patientId]);
  return (
    <Shell brand={t("Main Hospital")} who={me.own.name} role={me.caring ? t("Looking at {name}", { name: me.name }) : t("Patient")} prefs={prefs} t={shellLabels(t)}
      extra={<Assistant labels={assistantLabels(t, "patient")} />}
      groups={[{ items: [
        { href: "/portal", label: t("Home"), icon: "home" },
        { href: "/portal/appointments", label: t("Appointments"), icon: "calendar" },
        { href: "/portal/results", label: t("Test results"), icon: "lab" },
        { href: "/portal/medications", label: t("Medications"), icon: "pill" },
        { href: "/portal/documents", label: t("Documents"), icon: "doc" },
        { href: "/portal/bills", label: t("Bills"), icon: "billing" },
        { href: "/portal/messages", label: t("Messages"), icon: "message", count: n?.n },
        { href: "/portal/health", label: me.caring ? t("Health record") : t("My health"), icon: "health" },
        { href: "/portal/profile", label: me.caring ? t("Details") : t("My details"), icon: "staff" },
      ] }]}>
      <ShownRecord id={me.patientId}>
        {me.people.length > 0 && <RecordSwitch me={me} t={t} />}
        {children}
      </ShownRecord>
    </Shell>
  );
}
