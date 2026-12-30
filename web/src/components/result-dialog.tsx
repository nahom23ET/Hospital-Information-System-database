"use client";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { ChartLine, X } from "lucide-react";
import { LineChart, type Point } from "./charts";

export function ResultDialog({ name, unit, band, points, mark, words, change, t, children }: {
  name: string; unit: string; band?: [number, number]; points: Point[]; mark: number; words: { date: string; value: string }[]; change: string; children: ReactNode;
  t: { open: string; close: string; table: string; normal: string; date: string; result: string; noGraph: string };
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [shown, setShown] = useState(false);
  const id = useId();
  useEffect(() => { if (shown) ref.current?.showModal(); }, [shown]);
  return (
    <>
      <button type="button" className="row-open link inline-flex items-start gap-2 text-left" aria-haspopup="dialog" onClick={() => setShown(true)}>
        <ChartLine size={18} aria-hidden className="no-print mt-0.5 shrink-0" /><span>{name}<span className="sr-only">, {t.open}</span></span>
      </button>
      {/* Placed outside the results table, so the table's styles don't reach it. */}
      {shown && createPortal(
        <dialog ref={ref} aria-labelledby={id} onClose={() => setShown(false)}>
          <div className="flex items-start justify-between gap-4 border-b border-line px-5 py-4">
            <h2 id={id} className="text-xl font-bold">{name}</h2>
            <button type="button" className="btn btn-plain btn-sm" onClick={() => ref.current?.close()}><X size={18} aria-hidden /><span className="sr-only">{t.close}</span></button>
          </div>
          <div className="px-5 py-4">
            {children}
            {change && <p className="mb-4">{change}</p>}
            {words.length > 0 ? (
              <>
                <p className="mb-3 text-muted">{t.noGraph}</p>
                <table><thead><tr><th scope="col" className="pr-8 text-left">{t.date}</th><th scope="col" className="text-left">{t.result}</th></tr></thead>
                  <tbody>{words.map((w, i) => <tr key={i}><td className="py-1 pr-8">{w.date}</td><td>{w.value}</td></tr>)}</tbody></table>
              </>
            ) : <LineChart title={name} unit={unit} band={band} min={1} mark={mark} series={[{ name, points }]} tableLabel={t.table} normalLabel={t.normal} dateLabel={t.date} />}
          </div>
        </dialog>, document.body,
      )}
    </>
  );
}
