import type { Metadata } from "next";
import Link from "next/link";
import { getT } from "@/lib/i18n";
import { DEPARTMENTS, matches, publicDoctors, slug } from "@/lib/site";
import { nextOpen } from "@/lib/slots";
import { AutoSubmit } from "@/components/client";
import { DoctorCard } from "@/components/doctor-card";
import { PageHead, Select } from "@/components/ui";

export const metadata: Metadata = { title: "Doctors" };
export default async function Doctors({ searchParams }: { searchParams: Promise<{ q?: string; department?: string; language?: string }> }) {
  const { t, lang } = await getT();
  const sp = await searchParams, find = String(sp.q ?? "").trim().slice(0, 80);
  const all = await publicDoctors(), helps = (n: string) => DEPARTMENTS.find((d) => d.name === n)?.helps ?? "";
  const list = all.filter((d) => (!find || matches(find, t, d.provider_name, d.specialty, d.department_name, helps(d.department_name))) && (!sp.department || d.department_name === sp.department) && (!sp.language || d.languages.includes(sp.language)));
  const deps = find ? DEPARTMENTS.filter((d) => matches(find, t, d.name, d.about, d.helps)) : [];
  const open = await nextOpen(list.map((d) => d.provider_id));
  return (
    <div className="mx-auto max-w-6xl px-4 py-10 sm:px-6">
      <PageHead title={t("Doctors")} sub={t("{n} found", { n: list.length })} />
      <AutoSubmit className="mb-6 grid items-end gap-4 sm:grid-cols-2 lg:grid-cols-[2fr_1fr_1fr_auto]">
        <div><label className="label" htmlFor="find">{t("Name, department or problem")}</label><input id="find" name="q" type="search" className="input" defaultValue={find} /></div>
        <Select label={t("Department")} name="department" required={false} optional="" placeholder={t("All departments")} defaultValue={sp.department ?? ""} options={[...new Set(all.map((d) => d.department_name as string))].map((v) => ({ value: v, label: t(v) })).sort((a, b) => a.label.localeCompare(b.label, lang))} />
        <Select label={t("Speaks")} name="language" required={false} optional="" placeholder={t("Any language")} defaultValue={sp.language ?? ""} options={["English", "Spanish", "French"].map((v) => ({ value: v, label: t(v) }))} />
        <button className="btn btn-primary">{t("Search")}</button>
      </AutoSubmit>
      {deps.length > 0 && <p className="mb-6">{t("Departments that match")}: {deps.map((d, i) => <span key={d.name}>{i > 0 && ", "}<Link className="link" href={`/departments/${slug(d.name)}`}>{t(d.name)}</Link></span>)}</p>}
      {list.length ? <ul className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">{list.map((d) => <DoctorCard key={d.provider_id} d={d} next={open.get(d.provider_id)} t={t} lang={lang} />)}</ul>
        : <p>{t("No doctor matches.")} <Link className="link" href="/request">{t("Tell us what you need and we will find one for you.")}</Link></p>}
    </div>
  );
}
