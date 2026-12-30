import { moment, range } from "@/lib/chart-data";
import type { Row } from "@/lib/db";
import { day } from "@/lib/format";
import type { Lang, T } from "@/lib/i18n";
import { ResultDialog } from "./result-dialog";
import { Status } from "./ui";

const number = (r: Row) => (r.result_value && Number.isFinite(Number(r.result_value)) ? Number(r.result_value) : null);

/** The name of a test. Choosing it opens every result this patient has had for that test, as a graph. */
export function ResultTrend({ row, all, t, lang }: { row: Row; all: Row[]; t: T; lang: Lang }) {
  const same = all.filter((r) => r.lab_test_id === row.lab_test_id && r.result_value).sort((a, b) => moment(a.result_datetime) - moment(b.result_datetime) || a.lab_result_id - b.lab_result_id);
  const points = same.filter((r) => number(r) !== null);
  const here = points.findIndex((r) => r.lab_result_id === row.lab_result_id);
  const before = here > 0 ? points[here - 1] : undefined;
  const gap = before ? Number((number(row)! - number(before)!).toFixed(3)) : 0;
  const since = before && { n: `${Math.abs(gap)} ${row.unit ?? ""}`.trim(), d: day(before.result_datetime, lang) };
  return (
    <ResultDialog
      name={row.test_name} unit={row.unit ?? ""} band={range(row.reference_range)} mark={here}
      points={points.map((r) => ({ x: day(r.result_datetime, lang), y: number(r)!, at: moment(r.result_datetime) }))}
      words={here < 0 ? same.map((r) => ({ date: day(r.result_datetime, lang), value: r.result_value })) : []}
      change={since ? t(gap > 0 ? "Up {n} since {d}" : gap < 0 ? "Down {n} since {d}" : "No change since {d}", since) : same.length < 2 ? t("This is the first result for this test. The line will grow with the next one.") : ""}
      t={{ open: t("show graph"), close: t("Close"), table: t("Show as a table"), normal: t("Usual range"), date: t("Date"), result: t("Result"), noGraph: t("This test is reported in words, so here are the results as a list.") }}
    >
      <dl className="mb-4 grid grid-cols-2 gap-x-6 gap-y-3">
        <div><dt className="text-sm text-muted">{day(row.result_datetime, lang)}</dt><dd className="num text-2xl font-bold">{row.result_value} <span className="text-base font-normal text-muted">{row.unit}</span></dd></div>
        <div><dt className="text-sm text-muted">{t("Usual range")}</dt><dd className="font-semibold">{row.reference_range} {row.flag && <Status value={row.flag} label={t(row.flag)} />}</dd></div>
      </dl>
    </ResultDialog>
  );
}
