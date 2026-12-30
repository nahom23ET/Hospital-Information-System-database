import type { Row } from "./db";

type Limits = { usual: [number, number]; danger: [number, number] };
/** Danger is a score of 3 in NEWS2, the early warning score of the Royal College of Physicians. Usual is the common resting range for adults. */
const ADULT: Record<string, Limits> = {
  systolic_bp: { usual: [90, 139], danger: [90, 220] }, diastolic_bp: { usual: [60, 89], danger: [0, 999] }, heart_rate: { usual: [60, 100], danger: [40, 131] },
  respiratory_rate: { usual: [12, 20], danger: [8, 25] }, temperature: { usual: [36, 37.9], danger: [35, 99] }, oxygen_saturation: { usual: [95, 100], danger: [91, 999] },
};
const LABEL: Record<string, string> = { systolic_bp: "Upper blood pressure", diastolic_bp: "Lower blood pressure", heart_rate: "Heart rate", respiratory_rate: "Breathing", temperature: "Temperature", oxygen_saturation: "Oxygen" };
export type Level = "bad" | "warn" | undefined;

/** Heart rate, breathing and blood pressure differ by age in children, so only temperature and oxygen are checked under 16. */
export function level(key: string, value: number | null | undefined, age: number): { level: Level; word: "Low" | "High" | "" } {
  const l = ADULT[key];
  if (value == null || !l || (age < 16 && key !== "temperature" && key !== "oxygen_saturation")) return { level: undefined, word: "" };
  const low = value < l.usual[0] || value <= l.danger[0], high = value > l.usual[1] || value >= l.danger[1];
  return { level: value <= l.danger[0] || value >= l.danger[1] ? "bad" : low || high ? "warn" : undefined, word: low ? "Low" : high ? "High" : "" };
}
/** The measurements that need a doctor now, in words. */
export const dangers = (v: Row, age: number) => Object.keys(ADULT).filter((k) => level(k, v[k], age).level === "bad").map((k) => `${LABEL[k].toLowerCase()} ${v[k]}`);
