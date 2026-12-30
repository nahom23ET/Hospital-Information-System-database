import "server-only";
import { q } from "./db";

export type Search = Promise<Record<string, string | undefined>>;
type Option = { value: number | string; label: string };
const list = async (sql: string, params: unknown[] = []) => (await q(sql, params)) as unknown as Option[];

export const doctors = () => list("SELECT provider_id AS value, provider_name || ', ' || specialty AS label FROM v_provider WHERE is_active ORDER BY provider_name");
export const patients = () => list("SELECT patient_id AS value, last_name || ', ' || first_name || ' (' || mrn || ')' AS label FROM patients WHERE deleted_at IS NULL ORDER BY last_name, first_name");
export const openVisits = () => list("SELECT e.encounter_id AS value, p.last_name || ', ' || p.first_name || ' (' || p.mrn || '), ' || e.encounter_type AS label FROM encounters e JOIN patients p USING (patient_id) WHERE e.status = 'Open' AND e.deleted_at IS NULL ORDER BY p.last_name, p.first_name");
export const departments = () => list("SELECT d.department_id AS value, d.department_name || ', ' || f.facility_name AS label FROM departments d JOIN facilities f USING (facility_id) ORDER BY 2");
export const medications = () => list("SELECT medication_id AS value, concat_ws(' ', med_name, strength, form) AS label FROM medications ORDER BY med_name");
export const conditions = () => list("SELECT icd10_code AS value, description || ' (' || icd10_code || ')' AS label FROM icd10_codes ORDER BY description");
export const coworkers = (except: number) => list("SELECT employee_id AS value, e.first_name || ' ' || e.last_name || ', ' || position_name AS label FROM employees e JOIN positions USING (position_id) WHERE e.status = 'Active' AND employee_id <> $1 ORDER BY e.first_name, e.last_name", [except]);
