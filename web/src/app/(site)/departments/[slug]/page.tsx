import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { getT } from "@/lib/i18n";
import { DEPARTMENTS, publicDoctors, slug } from "@/lib/site";
import { nextOpen } from "@/lib/slots";
import { DoctorCard } from "@/components/doctor-card";
import { Note } from "@/components/ui";

type Props = { params: Promise<{ slug: string }> };
const find = async (p: Props["params"]) => { const s = (await p).slug; return DEPARTMENTS.find((d) => slug(d.name) === s) ?? notFound(); };
export async function generateMetadata({ params }: Props): Promise<Metadata> {
  return { title: (await getT()).t((await find(params)).name) };
}
export default async function DepartmentPage({ params }: Props) {
  const d = await find(params);
  const { t, lang } = await getT();
  const doctors = (await publicDoctors()).filter((x) => x.department_name === d.name);
  const open = await nextOpen(doctors.map((x) => x.provider_id));
  return (
    <div className="mx-auto max-w-6xl px-4 py-10 sm:px-6">
      <Link className="link py-1" href="/departments">{t("All departments")}</Link>
      <div className="mt-4 flex items-start gap-4"><d.icon aria-hidden size={40} className="mt-1 shrink-0 text-primary" /><div><h1 className="text-3xl font-bold sm:text-4xl">{t(d.name)}</h1><p className="mt-2 max-w-2xl text-lg">{t(d.about)}</p></div></div>
      {d.name === "Emergency" && <div className="mt-5 max-w-2xl"><Note tone="bad"><strong>{t("If someone's life is in danger, call 911 now.")}</strong></Note></div>}
      <h2 className="mt-8 text-xl font-bold">{t("What we help with")}</h2>
      <ul className="mt-2 flex flex-wrap gap-2">{t(d.helps).split(", ").map((x) => <li key={x} className="rounded-full bg-primary-soft px-4 py-1.5 font-semibold text-primary first-letter:uppercase">{x}</li>)}</ul>
      <Link className="btn btn-primary mt-6" href={`/request?department=${slug(d.name)}`}>{t("Request an appointment")}</Link>
      <h2 className="mt-10 text-xl font-bold">{t("Doctors")}</h2>
      {doctors.length ? <ul className="mt-3 grid gap-4 md:grid-cols-2">{doctors.map((x) => <DoctorCard key={x.provider_id} as="h3" d={x} next={open.get(x.provider_id)} t={t} lang={lang} />)}</ul>
        : <p className="mt-2 max-w-2xl">{t("Tell us what you need, and our front desk will find the right person on this team for you.")}</p>}
    </div>
  );
}
