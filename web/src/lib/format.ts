import type { Lang } from "./i18n";

const LOCALE: Record<Lang, string> = { en: "en-US", es: "es-US", fr: "fr-FR" };
const parse = (v: string) => new Date(v.replace(" ", "T").slice(0, 19) + (v.length > 10 ? "Z" : "T00:00:00Z"));
const fmt = (v: string | null | undefined, lang: Lang, o: Intl.DateTimeFormatOptions) => (v ? new Intl.DateTimeFormat(LOCALE[lang], { timeZone: "UTC", ...o }).format(parse(v)) : "");

export const day = (v?: string | null, lang: Lang = "en") => fmt(v, lang, { month: "short", day: "numeric", year: "numeric" });
export const longDay = (v?: string | null, lang: Lang = "en") => fmt(v, lang, { weekday: "long", month: "long", day: "numeric" });
export const time = (v?: string | null, lang: Lang = "en") => fmt(v, lang, { hour: "numeric", minute: "2-digit" }).replace(/\s/g, "\u00a0");
export const dayTime = (v?: string | null, lang: Lang = "en") => fmt(v, lang, { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
export const money = (v: number | null | undefined, lang: Lang = "en") => new Intl.NumberFormat(LOCALE[lang], { style: "currency", currency: "USD" }).format(v ?? 0);

/** Today in hospital time, as YYYY-MM-DD. */
export const today = () => new Intl.DateTimeFormat("en-CA", { timeZone: "America/Indiana/Indianapolis" }).format(new Date());
export function addDays(date: string, n: number) {
  const d = new Date(date + "T00:00:00Z");
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}
export function age(dob: string) {
  const [y, m, d] = dob.split("-").map(Number);
  const [ty, tm, td] = today().split("-").map(Number);
  return ty - y - (tm < m || (tm === m && td < d) ? 1 : 0);
}
export const isDate = (v: unknown): v is string => typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v) && !Number.isNaN(Date.parse(v));

const FREQ: Record<string, string> = { Daily: "once a day", BID: "twice a day", TID: "three times a day", QID: "four times a day", Nightly: "every night", PRN: "as needed" };
/** Turns shorthand such as "Q8H PRN" into words a patient can read. */
export function frequency(v?: string | null) {
  if (!v) return "";
  if (FREQ[v]) return FREQ[v];
  const m = v.match(/^Q(\d+)H( PRN)?$/);
  if (m) return `every ${m[1]} hours${m[2] ? " as needed" : ""}`;
  return v.replace(/\bBID\b/, "twice a day").replace(/^Daily/, "once a day").replace(/\bPRN\b/, "as needed").replace(/ x(\d+)/, " for $1");
}
export function everyHours(v?: string | null): number | null {
  if (!v || /PRN/.test(v)) return null;
  const m = v.match(/^Q(\d+)H/);
  if (m) return Number(m[1]);
  return { BID: 12, TID: 8, QID: 6 }[v] ?? 24;
}
const ROUTE: Record<string, string> = { PO: "by mouth", IV: "into a vein", IM: "into a muscle", SubQ: "under the skin", SQ: "under the skin", SL: "under the tongue", INH: "inhaled", Inhaled: "inhaled", Topical: "on the skin" };
export const route = (v?: string | null) => (v ? ROUTE[v] ?? v : "");
