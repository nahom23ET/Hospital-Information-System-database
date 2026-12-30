import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { bookFor } from "@/actions/hospital";
import { SlotPicker } from "@/components/slot-picker";
import { Note, PageHead } from "@/components/ui";

export const metadata = { title: "Book an appointment" };
export default async function Book({ searchParams }: { searchParams: Search }) {
  await staff("create_appointments");
  const { t, lang } = await getT();
  const [providers, people] = await Promise.all([q("SELECT provider_id, provider_name, specialty, department_name FROM v_provider JOIN departments USING (department_id) WHERE is_active"), q("SELECT patient_id, first_name, last_name, mrn FROM patients WHERE deleted_at IS NULL ORDER BY last_name, first_name")]);
  const sp = await searchParams;
  const r = /^\d{1,9}$/.test(sp.request ?? "") ? await one("SELECT r.*, d.department_name FROM appointment_requests r LEFT JOIN departments d USING (department_id) WHERE request_id = $1 AND status = 'New'", [sp.request]) : undefined;
  // What the person asked for fills in the form until someone changes it.
  const search = { ...sp, kind: sp.kind ?? (r?.visit_kind === "Video" ? "Video" : undefined), provider: sp.provider ?? (r?.provider_id ? String(r.provider_id) : undefined), department: sp.department ?? (r?.department_name ? t(r.department_name) : undefined) };
  return <><PageHead title={t("Book an appointment")} />{r && <div className="mb-5"><Note><strong>Request from {r.full_name}, {r.phone}.</strong> {r.reason} {{ Any: "", Morning: "Mornings are best.", Afternoon: "Afternoons are best." }[r.best_time as string]}</Note></div>}<SlotPicker providers={providers} patients={people} search={search} request={r?.request_id} action={bookFor} t={t} lang={lang} /></>;
}
