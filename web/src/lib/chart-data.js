import "server-only";
import { day } from "./format";

export function range(ref) {
  const m = ref?.match(/^(-?[\d.]+)\s*-\s*([\d.]+)$/);
  return m ? [Number(m[1]), Number(m[2])] : undefined;
}
/** Database times have no zone. Only the distance between them matters here. */
export const moment = (v) => Date.parse(v.replace(" ", "T") + "Z");
/** Groups results by test and keeps tests with at least two numeric values. */
export function trends(rows, lang) {
  const by = new Map();
  for (const r of [...rows].reverse()) if (r.result_value && Number.isFinite(Number(r.result_value))) by.set(r.test_name, [...(by.get(r.test_name) ?? []), r]);
  return [...by.entries()].filter(([, v]) => v.length > 1).map(([name, v]) => ({ name, unit: v[0].unit, band: range(v[0].reference_range), points: v.map((r) => ({ x: day(r.result_datetime, lang), y: Number(r.result_value), at: moment(r.result_datetime) })) }));
}
