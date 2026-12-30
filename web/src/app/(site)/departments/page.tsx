import type { Metadata } from "next";
import Link from "next/link";
import { getT } from "@/lib/i18n";
import { DEPARTMENTS, slug } from "@/lib/site";
import { PageHead } from "@/components/ui";

export const metadata: Metadata = { title: "Departments" };
export default async function Departments() {
  const { t } = await getT();
  return (
    <div className="mx-auto max-w-6xl px-4 py-10 sm:px-6">
      <PageHead title={t("Departments")} sub={t("Choose one to see its doctors and what it helps with.")} />
      <ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {DEPARTMENTS.map((d) => <li key={d.name} className="card relative p-5 hover:border-primary"><d.icon aria-hidden size={26} className="text-primary" /><h2 className="mt-3 text-lg font-bold"><Link className="after:absolute after:inset-0" href={`/departments/${slug(d.name)}`}>{t(d.name)}</Link></h2><p className="mt-1">{t(d.about)}</p><p className="mt-2 text-sm text-muted">{t(d.helps)}</p></li>)}
      </ul>
    </div>
  );
}
