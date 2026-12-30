import { notFound } from "next/navigation";
import { saw } from "@/lib/access";
import { staff } from "@/lib/auth";
import { getT } from "@/lib/i18n";
import { loadVisit, VisitSummary } from "@/components/visit-summary";

export const metadata = { title: "Visit summary" };
export default async function Summary({ params }: { params: Promise<{ id: string }> }) {
  const me = await staff("view_encounters");
  const { id } = await params;
  const [data, { t, lang }] = [await loadVisit(id), await getT()];
  if (!data) notFound();
  await saw(me, [data.visit.patient_id], "Visit summary");
  return <VisitSummary data={data} t={t} lang={lang} back={`/staff/visits/${id}`} />;
}
