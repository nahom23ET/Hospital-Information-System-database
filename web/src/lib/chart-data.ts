import "server-only";
import type { Row } from "./db";
import { day } from "./format";
import type { Lang } from "./i18n";

export function range(ref?: string | null): [number, number] | undefined {
  const m = ref?.match(/^(-?[\d.]+)\s*-\s*([\d.]+)$/);
  return m ? [Number(m[1]), Number(m[2])] : undefined;
}
/** Database times have no zone. Only the distance between them matters here. */
export const moment = (v: string) => Date.parse(v.replace(" ", "T") + "Z");
/** Groups results by test and keeps tests with at least two numeric values. */
export function trends(rows: Row[], lang: Lang) {
  const by = new Map<string, Row[]>();
  for (const r of [...rows].reverse()) if (r.result_value && Number.isFinite(Number(r.result_value))) by.set(r.test_name, [...(by.get(r.test_name) ?? []), r]);
  return [...by.entries()].filter(([, v]) => v.length > 1).map(([name, v]) => ({ name, unit: v[0].unit as string, band: range(v[0].reference_range), points: v.map((r) => ({ x: day(r.result_datetime, lang), y: Number(r.result_value), at: moment(r.result_datetime) })) }));
}
