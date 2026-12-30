import type { Row } from "@/lib/db";
import { level } from "@/lib/vitals";
import { Badge, Input, Pair } from "./ui";

/** A measurement with a word next to it when it is outside the usual range, so color is never the only sign. */
export function Reading({ value, unit = "", of, age, words = { Low: "Low", High: "High" } }: { value: string | number | null; unit?: string; of: [string, number | null][]; age: number; words?: { Low: string; High: string } }) {
  if (value === null || value === undefined) return <span className="text-muted">-</span>;
  const found = of.map(([k, v]) => level(k, v, age)), worst = found.find((x) => x.level === "bad") ?? found.find((x) => x.level);
  return <span className="inline-flex flex-wrap items-center gap-x-2"><span className="num font-semibold">{value}{unit}</span>{worst?.word && <Badge tone={worst.level}>{words[worst.word]}</Badge>}</span>;
}
type Words = { bp: string; hr: string; rr: string; temp: string; o2: string; kg: string; Low: string; High: string };
const EN: Words = { bp: "Blood pressure", hr: "Heart rate", rr: "Breathing", temp: "Temperature", o2: "Oxygen", kg: "Weight", Low: "Low", High: "High" };
export const readings = (v: Row, age: number, w: Words = EN): [string, React.ReactNode][] => [
  [w.bp, <Reading key="b" words={w} age={age} value={v.systolic_bp && `${v.systolic_bp}/${v.diastolic_bp}`} of={[["systolic_bp", v.systolic_bp], ["diastolic_bp", v.diastolic_bp]]} />],
  [w.hr, <Reading key="h" words={w} age={age} value={v.heart_rate} unit=" bpm" of={[["heart_rate", v.heart_rate]]} />],
  [w.rr, <Reading key="r" words={w} age={age} value={v.respiratory_rate} unit="/min" of={[["respiratory_rate", v.respiratory_rate]]} />],
  [w.temp, <Reading key="t" words={w} age={age} value={v.temperature} unit=" °C" of={[["temperature", v.temperature]]} />],
  [w.o2, <Reading key="o" words={w} age={age} value={v.oxygen_saturation} unit="%" of={[["oxygen_saturation", v.oxygen_saturation]]} />],
  [w.kg, <Reading key="k" words={w} age={age} value={v.weight_kg} unit=" kg" of={[]} />],
];
export const VitalFields = () => <>
  <Pair><Input label="Upper blood pressure" name="sys" type="number" inputMode="numeric" /><Input label="Lower blood pressure" name="dia" type="number" inputMode="numeric" /></Pair>
  <Pair><Input label="Heart rate (bpm)" name="hr" type="number" inputMode="numeric" /><Input label="Breaths per minute" name="rr" type="number" inputMode="numeric" /></Pair>
  <Pair><Input label="Temperature (°C)" name="temp" type="number" inputMode="decimal" step="0.1" /><Input label="Oxygen (%)" name="spo2" type="number" inputMode="decimal" step="0.1" /></Pair>
  <Pair><Input label="Weight (kg)" name="weight" type="number" inputMode="decimal" step="0.1" /><Input label="Height (cm)" name="height" type="number" inputMode="decimal" step="0.1" /></Pair>
</>;
