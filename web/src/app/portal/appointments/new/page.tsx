import type { Metadata } from "next";
import Link from "next/link";
import { patient } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { PageHead } from "@/components/ui";
import { SlotPicker } from "@/components/slot-picker";
import { bookVisit } from "@/actions/portal";

export const metadata: Metadata = { title: "Book an appointment" };

export default async function Book({ searchParams }: { searchParams: Promise<{ provider?: string; from?: string }> }) {
  await patient();
  const { t, lang } = await getT();
  const providers = await q("SELECT provider_id, provider_name, specialty FROM v_provider WHERE is_active AND specialty NOT IN ('Pathology', 'Radiology') ORDER BY specialty, provider_name");
  return (
    <>
      <PageHead title={t("Book an appointment")}><Link className="btn btn-plain" href="/portal/appointments">{t("Back")}</Link></PageHead>
      <SlotPicker providers={providers} search={await searchParams} action={bookVisit} t={t} lang={lang} />
    </>
  );
}
