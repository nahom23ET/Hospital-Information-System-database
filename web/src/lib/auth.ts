import "server-only";
import { cache } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { createHash, randomBytes, scryptSync, timingSafeEqual } from "node:crypto";
import { one, q } from "./db";

export type Staff = {
  kind: "staff"; userId: number; employeeId: number; providerId: number | null;
  name: string; role: string; position: string; perms: Set<string>;
};
export type Person = { patientId: number; name: string; relationship: string };
/** `patientId` and `name` are the record on screen. A caregiver can switch it to someone in `people`. */
export type Patient = {
  kind: "patient"; patientId: number; name: string; language: string | null;
  own: { patientId: number; name: string }; accountId: number; caring: Person | null; people: Person[];
};
export type Session = Staff | Patient;

const COOKIE = "sid";
const HOURS = 10;
const hash = (t: string) => createHash("sha256").update(t).digest("hex");

function passwordMatches(password: string, stored: string) {
  const [scheme, salt, key] = stored.split("$");
  if (scheme !== "scrypt" || !key) return false;
  const want = Buffer.from(key, "hex");
  return timingSafeEqual(scryptSync(password, salt, want.length), want);
}

/** One sign-in form serves staff and patients. Returns the page to open, or null. */
export async function signIn(username: string, password: string): Promise<string | null> {
  const name = username.trim().toLowerCase();
  const staff = await one(
    `SELECT u.user_id, u.password_hash, u.account_status = 'Active' AND e.status = 'Active' AS open FROM users u JOIN employees e USING (employee_id) WHERE lower(u.username) = $1 ORDER BY open DESC LIMIT 1`, [name]);
  const patient = staff?.open ? undefined : await one(
    `SELECT a.patient_account_id, a.password_hash, a.account_status = 'Active' AND p.deleted_at IS NULL AS open FROM patient_accounts a JOIN patients p USING (patient_id) WHERE lower(a.username) = $1 ORDER BY open DESC LIMIT 1`, [name]);
  const account = staff?.open || !patient?.open ? staff ?? patient : patient;
  const log = (action: string, status: string, reason: string | null) => q("SELECT audit_sign_in($1, $2, $3, $4, $5)", [action, account?.user_id ?? null, account?.patient_account_id ?? null, status, reason]);
  const wrong = !account ? "No account with this name" : !account.open ? "The account is locked or closed" : !passwordMatches(password, account.password_hash) ? "Wrong password" : null;
  if (!account || wrong) { await log("SIGN IN", "Failed", wrong); return null; }

  const token = randomBytes(32).toString("base64url");
  await q("DELETE FROM app_sessions WHERE expires_at < now()");
  await q("INSERT INTO app_sessions (token_hash, user_id, patient_account_id, expires_at) VALUES ($1, $2, $3, now() + make_interval(hours => $4))",
    [hash(token), account.user_id ?? null, account.patient_account_id ?? null, HOURS]);
  await log("SIGN IN", "Success", null);
  (await cookies()).set(COOKIE, token, { httpOnly: true, sameSite: "lax", secure: process.env.NODE_ENV === "production" && !process.env.INSECURE_COOKIES, path: "/", maxAge: HOURS * 3600 });
  return account.user_id ? "/staff" : "/portal";
}

export async function signOut() {
  const jar = await cookies();
  const token = jar.get(COOKIE)?.value;
  if (token) await q("WITH gone AS (DELETE FROM app_sessions WHERE token_hash = $1 RETURNING user_id, patient_account_id) SELECT audit_sign_in('SIGN OUT', user_id, patient_account_id, 'Success', NULL) FROM gone", [hash(token)]);
  jar.delete(COOKIE);
}

/** Shows the record of someone this person cares for, or their own again. */
export async function viewRecord(me: Patient, patientId: number) {
  const to = me.people.some((x) => x.patientId === patientId) ? patientId : null;
  await q("UPDATE app_sessions SET viewing_patient_id = $2 WHERE token_hash = $1 AND patient_account_id = $3", [hash((await cookies()).get(COOKIE)?.value ?? ""), to, me.accountId]);
}

export const getSession = cache(async (): Promise<Session | null> => {
  const token = (await cookies()).get(COOKIE)?.value;
  if (!token) return null;
  const s = await one("SELECT user_id, patient_account_id, viewing_patient_id FROM app_sessions WHERE token_hash = $1 AND expires_at > now()", [hash(token)]);
  if (!s) return null;
  if (s.user_id) {
    const u = await one(
      `SELECT u.user_id, u.employee_id, p.provider_id, concat(e.first_name, ' ', e.last_name) AS name, pos.position_name,
              (SELECT string_agg(r.role_name, ', ') FROM user_roles ur JOIN roles r USING (role_id) WHERE ur.user_id = u.user_id) AS role,
              ARRAY(SELECT DISTINCT pm.permission_name::text FROM user_roles ur JOIN role_permissions rp USING (role_id) JOIN permissions pm USING (permission_id) WHERE ur.user_id = u.user_id) AS perms
       FROM users u JOIN employees e USING (employee_id) LEFT JOIN positions pos USING (position_id)
       LEFT JOIN providers p ON p.employee_id = e.employee_id AND p.is_active AND p.deleted_at IS NULL
       WHERE u.user_id = $1 AND u.account_status = 'Active' AND e.status = 'Active'`, [s.user_id]);
    if (!u) return null;
    return { kind: "staff", userId: u.user_id, employeeId: u.employee_id, providerId: u.provider_id, name: u.name, role: u.role ?? "Staff", position: u.position_name ?? "", perms: new Set(u.perms) };
  }
  const p = await one(
    `SELECT p.patient_id, concat(coalesce(p.preferred_name, p.first_name), ' ', p.last_name) AS name, p.preferred_language
     FROM patient_accounts a JOIN patients p USING (patient_id) WHERE a.patient_account_id = $1 AND a.account_status = 'Active' AND p.deleted_at IS NULL`, [s.patient_account_id]);
  if (!p) return null;
  // Checked on every request, so access that was taken away stops at once.
  const people = (await q(
    `SELECT v.patient_id, v.relationship, concat(coalesce(p.preferred_name, p.first_name), ' ', p.last_name) AS name
     FROM v_live_proxy v JOIN patients p USING (patient_id) WHERE v.caregiver_account_id = $1 ORDER BY name`, [s.patient_account_id]))
    .map((x): Person => ({ patientId: x.patient_id, name: x.name, relationship: x.relationship }));
  const own = { patientId: p.patient_id, name: p.name };
  const caring = people.find((x) => x.patientId === s.viewing_patient_id) ?? null;
  return { kind: "patient", patientId: (caring ?? own).patientId, name: (caring ?? own).name, language: p.preferred_language, own, accountId: s.patient_account_id, caring, people };
});

/** For staff pages. Any one of the permissions is enough. */
export async function staff(...anyOf: string[]): Promise<Staff> {
  const s = await getSession();
  if (!s) redirect("/login");
  if (s.kind !== "staff") redirect("/portal");
  if (anyOf.length && !anyOf.some((p) => s.perms.has(p))) redirect("/staff?denied=1");
  return s;
}

export async function patient(): Promise<Patient> {
  const s = await getSession();
  if (!s) redirect("/login");
  if (s.kind !== "patient") redirect("/staff");
  return s;
}
