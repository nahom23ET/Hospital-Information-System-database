import type { Metadata } from "next";
import Link from "next/link";
import { patient } from "@/lib/auth";
import { one } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { PriceCheck, type OwnPlan, type PriceSearch } from "@/components/price-check";
import { PageHead } from "@/components/ui";

export const metadata: Metadata = { title: "Check a price" };
export default async function Estimate({ searchParams }: { searchParams: Promise<PriceSearch> }) {
  const me = await patient();
  const { t, lang } = await getT();
  const cover = await one<OwnPlan>("SELECT insurance_id, y.deductible_met, y.spent FROM patient_insurance JOIN v_plan_year y USING (patient_id, insurance_id) WHERE patient_id = $1 AND deleted_at IS NULL AND coalesce(expiration_date, current_date) >= current_date ORDER BY is_primary DESC, 1 LIMIT 1", [me.patientId]);
  return (
    <><PageHead title={t("Check a price")} sub={t("An estimate before you book, with or without insurance.")}><Link className="btn btn-plain" href="/portal/bills">{t("Back")}</Link></PageHead>
      <PriceCheck search={await searchParams} own={cover} t={t} lang={lang} /></>
  );
}
