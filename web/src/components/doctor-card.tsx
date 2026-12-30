import Link from "next/link";
import { longDay, time } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import type { Row } from "@/lib/db";

export function Initials({ name, big }: { name: string; big?: boolean }) {
  return <span aria-hidden className={`grid shrink-0 place-items-center rounded-full bg-primary-soft font-bold text-primary ${big ? "size-24 text-3xl" : "size-12"}`}>{name.split(" ").map((w) => w[0]).slice(0, 2).join("")}</span>;
}

export const spoken = (d: Row, t: T) => (d.languages as string[]).map((x) => t(x)).join(", ");
export const when = (at: string | undefined, t: T, lang: Lang) => (at ? `${longDay(at, lang)}, ${time(at, lang)}` : t("No open times soon"));

/** The whole card is one link. */
export function DoctorCard({ d, next, t, lang, as: H = "h2" }: { d: Row; next?: string; t: T; lang: Lang; as?: "h2" | "h3" }) {
  return (
    <li className="card relative flex gap-4 p-4 hover:border-primary">
      <Initials name={d.provider_name} />
      <div className="min-w-0">
        <H className="text-lg font-bold"><Link href={`/doctors/${d.provider_id}`} className="after:absolute after:inset-0">{d.provider_name}</Link></H>
        <p>{t(d.specialty)}<span className="block text-sm text-muted">{t(d.department_name)}</span></p>
        <p className="mt-2 text-sm"><span className="text-muted">{t("Next open time")}: </span><strong>{when(next, t, lang)}</strong></p>
        <p className="text-sm"><span className="text-muted">{t("Speaks")}: </span>{spoken(d, t)}</p>
      </div>
    </li>
  );
}
