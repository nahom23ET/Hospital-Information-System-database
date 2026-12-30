"use client";
import { useEffect, useRef, useState } from "react";

/** `at` is the moment in milliseconds. With it, points sit at their true distance in time. */
export type Point = { x: string; y: number; at?: number };
export type Series = { name: string; points: Point[] };
const INK = ["var(--s1)", "var(--s2)"];

function ticks(min: number, max: number) {
  const span = max - min || 1;
  const step = [0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 25, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000].find((s) => span / s <= 4) ?? span / 4;
  const out: number[] = [];
  for (let v = Math.floor(min / step) * step; v <= max + step * 0.999; v += step) out.push(Number(v.toFixed(4)));
  return out;
}

/** Line chart for one measure. `band` shades the normal range. */
export function LineChart({ title, unit = "", series, band, tableLabel = "Show as a table", normalLabel = "Normal range", dateLabel = "Date", min = 2, mark }: {
  title: string; unit?: string; series: Series[]; band?: [number, number]; tableLabel?: string; normalLabel?: string; dateLabel?: string; min?: number; mark?: number;
}) {
  const [at, setAt] = useState<number | null>(null);
  // Drawn at its real width, so the axis text stays readable on every screen.
  const [W, setW] = useState(480);
  const svg = useRef<SVGSVGElement>(null);
  useEffect(() => {
    if (!svg.current) return;
    const o = new ResizeObserver(([e]) => { if (e.contentRect.width > 0) setW(Math.round(e.contentRect.width)); });
    o.observe(svg.current);
    return () => o.disconnect();
  }, []);
  const xs = series[0]?.points.map((p) => p.x) ?? [];
  if (xs.length < min) return null;
  const H = 210, L = 44, R = 14, T = 12, B = 28;
  const all = series.flatMap((s) => s.points.map((p) => p.y)).concat(band ?? []);
  const t = ticks(Math.min(...all), Math.max(...all));
  const lo = t[0], hi = t[t.length - 1];
  const when = series[0].points.map((p) => p.at ?? NaN);
  const span = when[xs.length - 1] - when[0];
  const X = (i: number) => L + (W - L - R) * (xs.length === 1 ? 0.5 : span > 0 ? (when[i] - when[0]) / span : i / (xs.length - 1));
  const Y = (v: number) => T + ((hi - v) * (H - T - B)) / (hi - lo);
  const last = xs.length - 1;
  const move = (e: React.PointerEvent<SVGSVGElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    const px = ((e.clientX - r.left) / r.width) * W;
    setAt(xs.reduce((best, _, i) => (Math.abs(X(i) - px) < Math.abs(X(best) - px) ? i : best), 0));
  };
  return (
    <figure>
      <figcaption className="mb-1 flex flex-wrap items-baseline justify-between gap-x-4">
        <span className="font-semibold">{title}{unit && <span className="font-normal text-muted"> {unit}</span>}</span>
        <span className="flex gap-4 text-sm text-muted">
          {series.length > 1 && series.map((s, i) => <span key={s.name} className="flex items-center gap-1.5"><span aria-hidden className="h-0.5 w-4" style={{ background: INK[i] }} />{s.name}</span>)}
          {band && <span className="flex items-center gap-1.5"><span aria-hidden className="h-3 w-4 rounded-sm bg-good-soft" />{normalLabel}</span>}
        </span>
      </figcaption>
      <p className="h-6 text-sm num text-muted" aria-hidden>{at !== null && `${xs[at]}: ${series.map((s) => `${series.length > 1 ? s.name + " " : ""}${s.points[at].y}`).join(", ")} ${unit}`}</p>
      <svg ref={svg} viewBox={`0 0 ${W} ${H}`} height={H} className="block h-52 w-full touch-pan-y" role="img" aria-label={`${title}. ${series.map((s) => `${s.name}: ${last ? `${s.points[0].y} to ` : ""}${s.points[last].y} ${unit}`).join(". ")}`} onPointerMove={move} onPointerLeave={() => setAt(null)}>
        {band && <rect x={L} width={W - L - R} y={Y(Math.min(band[1], hi))} height={Math.max(0, Y(Math.max(band[0], lo)) - Y(Math.min(band[1], hi)))} fill="var(--good-soft)" />}
        {t.map((v) => <g key={v}><line x1={L} x2={W - R} y1={Y(v)} y2={Y(v)} stroke="var(--grid)" /><text x={L - 8} y={Y(v) + 4} textAnchor="end" fontSize="13" fill="var(--muted)">{v.toLocaleString("en-US")}</text></g>)}
        <text x={last ? L : X(0)} y={H - 6} fontSize="13" fill="var(--muted)" textAnchor={last ? "start" : "middle"}>{xs[0]}</text>
        {last > 0 && <text x={W - R} y={H - 6} fontSize="13" fill="var(--muted)" textAnchor="end">{xs[last]}</text>}
        {mark !== undefined && <circle cx={X(mark)} cy={Y(series[0].points[mark].y)} r={9} fill="none" stroke={INK[0]} strokeWidth="2" />}
        {at !== null && <line x1={X(at)} x2={X(at)} y1={T} y2={H - B} stroke="var(--field)" />}
        {series.map((s, i) => (
          <g key={s.name}>
            <polyline fill="none" stroke={INK[i]} strokeWidth="2" strokeLinejoin="round" points={s.points.map((p, k) => `${X(k)},${Y(p.y)}`).join(" ")} />
            {s.points.map((p, k) => (s.points.length <= 12 || k === at || k === last) && <circle key={k} cx={X(k)} cy={Y(p.y)} r={k === at ? 5.5 : 4} fill={INK[i]} stroke="var(--surface)" strokeWidth="2" />)}
          </g>
        ))}
      </svg>
      <details className="mt-1 text-sm">
        <summary className="link w-fit cursor-pointer">{tableLabel}</summary>
        <table className="mt-2 num"><thead><tr><th className="pr-6 text-left">{dateLabel}</th>{series.map((s) => <th key={s.name} className="pr-6 text-left">{s.name}</th>)}</tr></thead>
          <tbody>{xs.map((x, i) => <tr key={i}><td className="pr-6">{x}</td>{series.map((s) => <td key={s.name} className="pr-6">{s.points[i].y}</td>)}</tr>)}</tbody></table>
      </details>
    </figure>
  );
}

/** Horizontal bars with the value written at the end, so no axis is needed. */
export function Bars({ title, rows, format = "number" }: { title: string; rows: { label: string; value: number; href?: string }[]; format?: "number" | "money" }) {
  const max = Math.max(...rows.map((r) => r.value), 1);
  const show = (v: number) => (format === "money" ? "$" + Math.round(v).toLocaleString("en-US") : v.toLocaleString("en-US"));
  return (
    <figure>
      <figcaption className="mb-3 font-semibold">{title}</figcaption>
      <ul className="grid gap-2">
        {rows.map((r) => (
          <li key={r.label} className="grid grid-cols-[minmax(6rem,38%)_1fr] items-center gap-3 text-sm" title={`${r.label}: ${show(r.value)}`}>
            <span className="text-right leading-tight">{r.label}</span>
            <span className="flex items-center gap-2"><span aria-hidden className="h-5 rounded-r" style={{ width: `calc((100% - 5.5rem) * ${r.value / max})`, minWidth: r.value ? 3 : 0, background: "var(--s1)" }} /><span className="num font-semibold">{show(r.value)}</span></span>
          </li>
        ))}
      </ul>
    </figure>
  );
}
