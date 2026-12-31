import "server-only";
import { q } from "./db";
import { addDays, today } from "./format";

const min = (s) => Number(s.slice(11, 13)) * 60 + Number(s.slice(14, 16));

function* freeDays(busy, from, now) {
  for (let d = from < today() ? today() : from, i = 0; i < 40; d = addDays(d, 1), i++) {
    const w = new Date(d + "T00:00:00Z").getUTCDay();
    if (w === 0 || w === 6) continue;
    const times = [];
    for (let m = 510; m <= 990; m += 30) {
      const hhmm = `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
      if (`${d} ${hhmm}` > now && !busy.some((x) => x.d === d && x.a < m + 30 && x.b > m)) times.push(`${d} ${hhmm}`);
    }
    if (times.length) yield { date: d, times };
  }
}

async function booked(providerIds, from) {
  const [rows, [{ now }]] = await Promise.all([
    q("SELECT provider_id, appt_datetime, duration_minutes FROM appointments WHERE provider_id = ANY($1) AND status = 'Scheduled' AND appt_datetime >= $2::date AND appt_datetime < $2::date + 45", [providerIds, from]),
    q("SELECT to_char(localtimestamp + interval '1 hour', 'YYYY-MM-DD HH24:MI') AS now"),
  ]);
  const busy = (id) => rows.filter((r) => r.provider_id === id).map((r) => ({ d: r.appt_datetime.slice(0, 10), a: min(r.appt_datetime), b: min(r.appt_datetime) + r.duration_minutes }));
  return { busy, now: now };
}

/** The next open half-hour times for a provider, 8:30 to 16:30 on weekdays. */
export async function openDays(providerId, from, count = 5) {
  const { busy, now } = await booked([providerId], from);
  return [...freeDays(busy(providerId), from, now)].slice(0, count);
}

/** The first open time of each provider. */
export async function nextOpen(providerIds) {
  const { busy, now } = await booked(providerIds, today());
  return new Map(providerIds.map((id) => [id, freeDays(busy(id), today(), now).next().value?.times[0]]));
}
