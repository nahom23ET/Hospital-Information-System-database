import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { bookFor } from "@/actions/hospital";
import { SlotPicker } from "@/components/slot-picker";
import { PageHead } from "@/components/ui";

export const metadata = { title: "Book an appointment" };
export default async function Book({ searchParams }: { searchParams: Search }) {
  await staff("create_appointments");
  const { t, lang } = await getT();
  const [providers, people] = await Promise.all([q("SELECT provider_id, provider_name, specialty, department_name FROM v_provider JOIN departments USING (department_id) WHERE is_active"), q("SELECT patient_id, first_name, last_name, mrn FROM patients WHERE deleted_at IS NULL ORDER BY last_name, first_name")]);
  return <><PageHead title={t("Book an appointment")} /><SlotPicker providers={providers} patients={people} search={await searchParams} action={bookFor} t={t} lang={lang} /></>;
}
