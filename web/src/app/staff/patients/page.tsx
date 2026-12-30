import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { age, day } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { Card, PageHead, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Patients" };
const SIZE = 25;

export default async function Patients({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_patients");
  const { t } = await getT();
  const sp = await searchParams;
  const find = (sp.q ?? "").trim().slice(0, 100), page = Math.max(1, Math.trunc(Number(sp.page)) || 1), mine = sp.mine === "1" && me.providerId;
  const rows = await q(
    `SELECT p.*, count(*) OVER () AS total, e.encounter_id, e.encounter_type,
            (SELECT string_agg(al.allergen_name, ', ') FROM patient_allergies pa JOIN allergies al USING (allergy_id) WHERE pa.patient_id = p.patient_id AND pa.status = 'Active') AS allergies
     FROM patients p LEFT JOIN LATERAL (SELECT encounter_id, encounter_type FROM encounters WHERE patient_id = p.patient_id AND status = 'Open' AND deleted_at IS NULL ORDER BY admit_datetime DESC LIMIT 1) e ON true
     WHERE p.deleted_at IS NULL
       AND ($1 = '' OR p.mrn ILIKE '%' || $1 || '%' OR concat_ws(' ', p.first_name, p.last_name) ILIKE '%' || $1 || '%' OR p.preferred_name ILIKE '%' || $1 || '%' OR p.dob::text = $1
            OR (length(regexp_replace($1, '\\D', '', 'g')) >= 4 AND regexp_replace(p.phone, '\\D', '', 'g') LIKE '%' || regexp_replace($1, '\\D', '', 'g') || '%'))
       AND ($2::int IS NULL OR EXISTS (SELECT 1 FROM encounters x WHERE x.patient_id = p.patient_id AND x.attending_provider_id = $2) OR EXISTS (SELECT 1 FROM appointments x WHERE x.patient_id = p.patient_id AND x.provider_id = $2))
     ORDER BY p.last_name, p.first_name, p.patient_id LIMIT ${SIZE} OFFSET $3`, [find.replace(/[%_\\]/g, "\\$&"), mine || null, (page - 1) * SIZE]);
  const total = rows[0]?.total ?? 0;
  const link = (n: number) => `?${new URLSearchParams({ ...(find ? { q: find } : {}), ...(mine ? { mine: "1" } : {}), page: String(n) })}`;
  return (
    <>
      <PageHead title={t("Patients")} sub={`${total} found`}>{me.perms.has("create_patients") && <Link className="btn btn-primary" href="/staff/patients/new">Register a patient</Link>}</PageHead>
      <Stack>
        <form role="search" className="flex flex-wrap items-end gap-3">
          <div className="min-w-60 flex-1"><label className="label" htmlFor="find">Search by name, record number, phone or date of birth</label><input id="find" name="q" type="search" className="input" defaultValue={find} /></div>
          {me.providerId && <label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="mine" value="1" defaultChecked={!!mine} className="size-5" />Only my patients</label>}
          <button className="btn btn-primary">Search</button>
        </form>
        <Card flush><Table caption="Patients" head={["Patient", "Born", "Allergies", "Now", ""]} empty="No patient matches. Check the spelling or try the record number." rows={rows.map((p) => [
          <><Link key="n" className="link font-semibold" href={`/staff/patients/${p.patient_id}`}>{p.last_name}, {p.first_name}</Link> <span className="block text-sm text-muted">{p.mrn}</span></>,
          `${day(p.dob)} (${age(p.dob)}), ${p.sex}`, p.allergies ? <span key="a" className="font-semibold text-bad">{p.allergies}</span> : "None known",
          p.encounter_id ? <Status key="s" value="Open" label={`${p.encounter_type} visit`} /> : "Not in hospital",
          p.encounter_id && me.perms.has("view_encounters") ? <Link key="v" className="link" href={`/staff/visits/${p.encounter_id}`}>Open visit<span className="sr-only"> of {p.first_name} {p.last_name}</span></Link> : null])} /></Card>
        {total > SIZE && <nav aria-label="Pages" className="flex items-center gap-3">{page > 1 && <Link className="btn btn-plain" href={link(page - 1)}>Previous</Link>}<span>Page {page} of {Math.ceil(total / SIZE)}</span>{page * SIZE < total && <Link className="btn btn-plain" href={link(page + 1)}>Next</Link>}</nav>}
      </Stack>
    </>
  );
}
