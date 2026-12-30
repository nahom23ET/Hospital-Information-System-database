import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { getSession } from "@/lib/auth";
import { getT } from "@/lib/i18n";
import { longDay, time, today } from "@/lib/format";
import { DEPARTMENTS, publicDoctors, slug } from "@/lib/site";
import { openDays } from "@/lib/slots";
import { Initials, spoken } from "@/components/doctor-card";
import { Card, Facts, Stack } from "@/components/ui";

type Props = { params: Promise<{ id: string }> };
const find = async (p: Props["params"]) => { const { id } = await p; return (await publicDoctors()).find((d) => String(d.provider_id) === id) ?? notFound(); };
export async function generateMetadata({ params }: Props): Promise<Metadata> {
  return { title: (await find(params)).provider_name };
}
export default async function DoctorPage({ params }: Props) {
  const d = await find(params);
  const { t, lang } = await getT();
  const [me, days] = await Promise.all([getSession(), openDays(d.provider_id, today(), 3)]);
  const dep = DEPARTMENTS.find((x) => x.name === d.department_name);
  const book = me?.kind === "patient" ? `/portal/appointments/new?provider=${d.provider_id}` : `/request?provider=${d.provider_id}`;
  const label = me?.kind === "patient" ? t("Book an appointment") : t("Request an appointment");
  return (
    <div className="mx-auto max-w-4xl px-4 py-10 sm:px-6">
      <Link className="link py-1" href="/doctors">{t("All doctors")}</Link>
      <div className="mb-6 mt-4 flex flex-wrap items-center gap-5">
        <Initials big name={d.provider_name} />
        <div className="min-w-0 flex-1 basis-60"><h1 className="text-3xl font-bold">{d.provider_name}</h1><p className="mt-1 text-lg">{t(d.specialty)}</p></div>
        <Link className="btn btn-primary" href={book}>{label}</Link>
      </div>
      <Stack>
        <Card title={t("About")}>
          {dep && <p className="mb-4">{t("{name} works in our {department} team. The team often helps with:", { name: d.provider_name, department: t(dep.name) })} {t(dep.helps).toLowerCase()}.</p>}
          <Facts items={[[t("Role"), t(d.title)], [t("Department"), dep ? <Link key="d" className="link" href={`/departments/${slug(dep.name)}`}>{t(dep.name)}</Link> : t(d.department_name)], [t("Speaks"), spoken(d, t)], [t("At this hospital since"), d.since]]} />
        </Card>
        <Card title={t("Next open times")}>
          {days.length ? <ul className="grid gap-4 sm:grid-cols-3">{days.map((x) => <li key={x.date}><p className="font-semibold">{longDay(x.date, lang)}</p><p className="num text-muted">{x.times.slice(0, 5).map((s) => time(s, lang)).join(", ")}{x.times.length > 5 && ` ${t("and {n} more", { n: x.times.length - 5 })}`}</p></li>)}</ul> : <p>{t("No open times soon")}</p>}
          <p className="mt-4 text-sm text-muted">{d.department_name === "Emergency" ? t("Visits last 30 minutes, in person.") : t("Visits last 30 minutes, in person or by video.")}</p>
        </Card>
      </Stack>
    </div>
  );
}
