import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { patient } from "@/lib/auth";
import { getT } from "@/lib/i18n";
import { VisitSummary, loadVisit } from "@/components/visit-summary";

export const metadata: Metadata = { title: "Visit summary" };

export default async function Document({ params }: { params: Promise<{ id: string }> }) {
  const me = await patient();
  const { t, lang } = await getT();
  const v = await loadVisit((await params).id);
  if (!v || v.visit.patient_id !== me.patientId) notFound();
  return <VisitSummary data={v} t={t} lang={lang} back="/portal/documents" />;
}
