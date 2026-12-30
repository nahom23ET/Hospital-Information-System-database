import "server-only";
import type { Staff } from "./auth";
import { q } from "./db";

/** Every look at a patient's record is kept. Repeat looks at the same part within ten minutes count once. */
export async function saw(me: Staff, patients: (number | string)[], section: string) {
  if (!patients.length) return;
  await q(`INSERT INTO chart_access_logs (user_id, patient_id, accessed_at, section_viewed) SELECT $1::int, p, localtimestamp, $3::varchar FROM (SELECT DISTINCT unnest($2::int[]) AS p) x
    WHERE NOT EXISTS (SELECT 1 FROM chart_access_logs l WHERE l.user_id = $1 AND l.patient_id = p AND l.section_viewed = $3::varchar AND l.accessed_at > localtimestamp - interval '10 minutes')`, [me.userId, patients.map(Number), section]);
}
