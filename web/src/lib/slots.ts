import "server-only";
import { q } from "./db";
import { addDays, today } from "./format";

/** The next open half-hour times for a provider, 8:30 to 16:30 on weekdays. */
export async function openDays(providerId: number, from: string, count = 5) {
  const taken = await q("SELECT appt_datetime, duration_minutes FROM appointments WHERE provider_id = $1 AND status = 'Scheduled' AND appt_datetime >= $2::date AND appt_datetime < $2::date + 45", [providerId, from]);
  const [{ now }] = await q("SELECT to_char(localtimestamp + interval '1 hour', 'YYYY-MM-DD HH24:MI') AS now");
  const min = (s: string) => Number(s.slice(11, 13)) * 60 + Number(s.slice(14, 16));
  const busy = taken.map((r) => ({ d: r.appt_datetime.slice(0, 10), a: min(r.appt_datetime), b: min(r.appt_datetime) + r.duration_minutes }));
  const days: { date: string; times: string[] }[] = [];
  for (let d = from < today() ? today() : from, i = 0; days.length < count && i < 40; d = addDays(d, 1), i++) {
    const w = new Date(d + "T00:00:00Z").getUTCDay();
    if (w === 0 || w === 6) continue;
    const times: string[] = [];
    for (let m = 510; m <= 990; m += 30) {
      const hhmm = `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
      if (`${d} ${hhmm}` > now && !busy.some((x) => x.d === d && x.a < m + 30 && x.b > m)) times.push(`${d} ${hhmm}`);
    }
    if (times.length) days.push({ date: d, times });
  }
  return days;
}
