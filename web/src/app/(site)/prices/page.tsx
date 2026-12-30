import type { Metadata } from "next";
import { getT } from "@/lib/i18n";
import { PriceCheck } from "@/components/price-check";
import { PageHead } from "@/components/ui";

export const metadata: Metadata = { title: "Prices" };
export default async function Prices({ searchParams }: { searchParams: Promise<{ service?: string; plan?: string }> }) {
  const { t, lang } = await getT();
  return <div className="mx-auto max-w-3xl px-4 py-10 sm:px-6"><PageHead title={t("Check a price")} sub={t("An estimate before you book, with or without insurance.")} /><PriceCheck search={await searchParams} t={t} lang={lang} /></div>;
}
