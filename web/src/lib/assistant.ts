import "server-only";
import type { Patient, Session, Staff } from "./auth";
import { q, one } from "./db";
import { dayTime, day, frequency, money } from "./format";
import type { Lang, T } from "./i18n";

export type Answer = { text: string; links?: { href: string; label: string }[] };
/** One thing the assistant can look up. `words` lets it work without an AI model. */
export type Lookup = { name: string; about: string; words: RegExp; needsText?: boolean; run: (text: string) => Promise<Answer> };

const list = (rows: string[], none: string) => (rows.length ? rows.map((r) => `• ${r}`).join("\n") : none);

function patientLookups(me: Patient, t: T, lang: Lang): Lookup[] {
  const id = [me.patientId];
  return [
    { name: "appointments", about: "The patient's upcoming appointments", words: /appoint|visit|schedule|book|cita|visita|rendez|when.*(see|doctor)/i, run: async () => {
      const r = await q("SELECT a.appt_datetime, v.provider_name, d.department_name FROM appointments a JOIN v_provider v USING (provider_id) LEFT JOIN departments d ON d.department_id = a.department_id WHERE patient_id = $1 AND a.status = 'Scheduled' AND appt_datetime >= localtimestamp ORDER BY 1 LIMIT 5", id);
      return { text: list(r.map((x) => `${dayTime(x.appt_datetime, lang)}, ${x.provider_name}, ${t(x.department_name ?? "")}`), t("You have no upcoming appointments.")), links: [{ href: "/portal/appointments", label: t("Appointments") }, { href: "/portal/appointments/new", label: t("Book an appointment") }] };
    } },
    { name: "bills", about: "What the patient owes", words: /bill|owe|pay|cost|money|factura|debo|deuda|pagar|dois|payer|insur|segur|assur/i, run: async () => {
      const r = await q("SELECT * FROM v_claim_balance WHERE patient_id = $1 AND patient_owes > 0 ORDER BY admit_datetime", id);
      const sum = r.reduce((s, x) => s + x.patient_owes, 0);
      return { text: r.length ? `${t("You owe")} ${money(sum, lang)}\n${list(r.map((x) => `${day(x.admit_datetime, lang)}: ${money(x.patient_owes, lang)}`), "")}` : t("Nothing to pay right now"), links: [{ href: "/portal/bills", label: t("Bills") }] };
    } },
    { name: "results", about: "The patient's latest lab results", words: /result|lab|test|blood|a1c|sugar|glucose|scan|x-?ray|resultado|prueba|análisis|analisis|résultat|analyse/i, run: async () => {
      const r = await q("SELECT lt.test_name, lt.unit, lt.reference_range, r.result_value, r.flag, r.result_datetime FROM lab_results r JOIN lab_orders o USING (lab_order_id) JOIN encounters e USING (encounter_id) JOIN lab_tests lt USING (lab_test_id) WHERE e.patient_id = $1 ORDER BY result_datetime DESC LIMIT 6", id);
      return { text: list(r.map((x) => `${x.test_name}: ${x.result_value} ${x.unit ?? ""} (${t(x.flag ?? "")}), ${day(x.result_datetime, lang)}`), t("No test results yet.")) + `\n\n${t("Your doctor can explain what a result means for you.")}`, links: [{ href: "/portal/results", label: t("Test results") }] };
    } },
    { name: "medications", about: "The patient's current prescriptions and refills", words: /medic|drug|pill|prescri|refill|dose|receta|pastilla|médic|ordonnance/i, run: async () => {
      const r = await q("SELECT m.med_name, m.strength, p.dose, p.frequency FROM prescriptions p JOIN medications m USING (medication_id) WHERE patient_id = $1 AND p.status = 'Active' AND (end_date IS NULL OR end_date >= current_date)", id);
      return { text: list(r.map((x) => `${x.med_name} ${x.strength ?? ""}: ${x.dose}, ${t(frequency(x.frequency))}`), t("No active prescriptions.")), links: [{ href: "/portal/medications", label: t("Medications") }] };
    } },
    { name: "allergies_and_conditions", about: "The patient's allergies, conditions and vaccines", words: /allerg|alerg|condition|problem|vaccin|vacuna|shot|enfermedad|maladie/i, run: async () => {
      const [a, c] = await Promise.all([q("SELECT allergen_name FROM patient_allergies JOIN allergies USING (allergy_id) WHERE patient_id = $1 AND status = 'Active'", id), q("SELECT problem_name FROM patient_problems WHERE patient_id = $1 AND status = 'Active'", id)]);
      return { text: `${t("Allergies")}: ${a.map((x) => x.allergen_name).join(", ") || t("No known allergies.")}\n${t("Conditions")}: ${c.map((x) => x.problem_name).join(", ") || t("Nothing recorded.")}`, links: [{ href: "/portal/health", label: t("My health") }] };
    } },
    { name: "contact_the_care_team", about: "How to message a doctor", words: /messag|contact|doctor|nurse|question|mensaje|médico|médecin|docteur/i, run: async () => ({ text: t("You can write to your care team in Messages. In an emergency, call 911."), links: [{ href: "/portal/messages", label: t("Messages") }] }) },
  ];
}

function staffLookups(me: Staff): Lookup[] {
  const all: (Lookup & { perm?: string })[] = [
    { name: "what_needs_attention", about: "Counts of open work for this role", words: /attention|to.?do|urgent|pending|work|priorit/i, run: async () => {
      const w = await worklist(me);
      return { text: list(w.filter((x) => x.count).map((x) => `${x.label}: ${x.count}`), "Nothing is waiting for you right now."), links: w.filter((x) => x.count).slice(0, 4).map((x) => ({ href: x.href, label: x.label })) };
    } },
    { name: "todays_schedule", about: "Appointments today", perm: "view_appointments", words: /schedule|appointment|today|calendar/i, run: async () => {
      const r = await q("SELECT a.appt_datetime, a.status, p.first_name, p.last_name, v.provider_name FROM appointments a JOIN patients p USING (patient_id) JOIN v_provider v USING (provider_id) WHERE appt_datetime::date = current_date AND a.status <> 'Cancelled' AND ($1::int IS NULL OR a.provider_id = $1) ORDER BY 1 LIMIT 15", [me.providerId]);
      return { text: list(r.map((x) => `${dayTime(x.appt_datetime)}, ${x.first_name} ${x.last_name} with ${x.provider_name}`), "No appointments today."), links: [{ href: "/staff/appointments", label: "Appointments" }] };
    } },
    { name: "beds", about: "Free and occupied beds", perm: "view_beds", words: /\bbeds?\b|ward|free room|admit/i, run: async () => {
      const r = await q("SELECT r.room_type, count(*) FILTER (WHERE b.status = 'Available') AS free, count(*) AS total FROM beds b JOIN rooms r USING (room_id) WHERE b.deleted_at IS NULL GROUP BY 1 ORDER BY 1");
      return { text: list(r.map((x) => `${x.room_type}: ${x.free} free of ${x.total}`), "No beds are set up."), links: [{ href: "/staff/beds", label: "Bed board" }] };
    } },
    { name: "safety_alerts", about: "Open medication and imaging safety alerts", perm: "view_alerts", words: /alert|interaction|allerg|safety|warning/i, run: async () => {
      const r = await q("SELECT a.severity, a.message, p.first_name, p.last_name FROM clinical_alerts a JOIN patients p USING (patient_id) WHERE a.status = 'Open' ORDER BY array_position(ARRAY['Contraindicated','Major','Moderate','Minor'], a.severity) LIMIT 6");
      return { text: list(r.map((x) => `${x.severity}, ${x.first_name} ${x.last_name}: ${x.message}`), "No open alerts."), links: [{ href: "/staff/alerts", label: "Safety alerts" }] };
    } },
    { name: "low_stock", about: "Supplies that are running low", perm: "manage_inventory", words: /stock|inventory|suppl|reorder/i, run: async () => {
      const r = await q("SELECT i.item_name, i.reorder_level, coalesce(sum(s.quantity_on_hand), 0) AS n FROM inventory_items i LEFT JOIN inventory_stock s USING (item_id) GROUP BY i.item_id HAVING coalesce(sum(s.quantity_on_hand), 0) < i.reorder_level");
      return { text: list(r.map((x) => `${x.item_name}: ${x.n} left, reorder at ${x.reorder_level}`), "Nothing is below its reorder level."), links: [{ href: "/staff/inventory", label: "Supplies" }] };
    } },
    { name: "claims", about: "Totals of insurance claims by status", perm: "view_claims", words: /claim|billing|denied|insur|revenue/i, run: async () => {
      const r = await q("SELECT claim_status, count(*) AS n, sum(total_amount) AS total FROM claims GROUP BY 1 ORDER BY 2 DESC");
      return { text: list(r.map((x) => `${x.claim_status}: ${x.n} claims, ${money(x.total)}`), "No claims."), links: [{ href: "/staff/billing", label: "Billing" }] };
    } },
    { name: "find_patient", about: "Find a patient by name or record number. The input is only the name or number.", needsText: true, perm: "view_patients", words: /find|patient|look up|search|mrn|who is/i, run: async (text) => {
      const term = text.replace(/\b(find|the|patient|patients|look|up|search|for|who|is|show|me|chart|of|record)\b/gi, " ").replace(/[^\p{L}\p{N}\s'-]/gu, " ").replace(/\s+/g, " ").trim();
      if (!term) return { text: "Type a name or a record number, for example: find William Jackson", links: [{ href: "/staff/patients", label: "Patients" }] };
      const r = await q("SELECT patient_id, mrn, first_name, last_name, dob FROM patients WHERE deleted_at IS NULL AND (concat(first_name, ' ', last_name) ILIKE $1 OR mrn ILIKE $1) ORDER BY last_name LIMIT 6", [`%${term}%`]);
      const chart = me.perms.has("view_encounters");
      return { text: list(r.map((x) => `${x.first_name} ${x.last_name}, ${x.mrn}, born ${day(x.dob)}`), `No patient matches "${term}".`), links: chart ? r.map((x) => ({ href: `/staff/patients/${x.patient_id}`, label: `${x.first_name} ${x.last_name}` })) : undefined };
    } },
  ];
  return all.filter((l) => !l.perm || me.perms.has(l.perm));
}

export const lookups = (me: Session, t: T, lang: Lang): Lookup[] => (me.kind === "patient" ? patientLookups(me, t, lang) : staffLookups(me));

export type Work = { label: string; count: number; href: string; tone?: "bad" | "warn" };
/** The open work each role can act on. Shown on the staff home page and used by the assistant. */
export async function worklist(me: Staff): Promise<Work[]> {
  const defs: [string, Work["tone"], string, string, string, boolean?][] = [
    ["override_clinical_alerts", "bad", "Serious safety alerts to review", "/staff/alerts", "SELECT count(*) n FROM clinical_alerts WHERE status = 'Open' AND severity IN ('Contraindicated','Major')"],
    ["create_encounters", "warn", "My patients ready to be seen", "/staff/waiting", "SELECT count(*) n FROM v_waiting_room WHERE stage = 'Ready' AND (provider_id IS NULL OR provider_id = $1)", true],
    ["record_vitals", "warn", "Patients waiting for vital signs", "/staff/waiting", "SELECT count(*) n FROM v_waiting_room WHERE stage = 'Nurse'"],
    ["edit_appointments", undefined, "People in the waiting room", "/staff/waiting", "SELECT count(*) n FROM v_waiting_room WHERE stage IN ('Nurse', 'Ready')"],
    ["prescribe_medications", undefined, "My appointments today", "/staff/appointments", "SELECT count(*) n FROM appointments WHERE provider_id = $1 AND appt_datetime::date = current_date AND status = 'Scheduled'", true],
    ["send_patient_messages", undefined, "Patient messages to answer", "/staff/messages", `SELECT count(*) n FROM (SELECT DISTINCT ON (patient_id, provider_id) sent_by, provider_id FROM patient_messages ORDER BY patient_id, provider_id, sent_at DESC, message_id DESC) x WHERE sent_by = 'Patient' AND ($1::int IS NULL OR provider_id = $1)`, true],
    ["sign_clinical_notes", undefined, "My notes to sign", "/staff/notes", "SELECT count(*) n FROM clinical_notes WHERE note_status = 'Draft' AND provider_id = $1", true],
    ["administer_medications", undefined, "Medication orders on the wards", "/staff/doses", "SELECT count(*) n FROM medication_orders mo JOIN encounters e USING (encounter_id) WHERE mo.status = 'Active' AND e.status = 'Open' AND e.deleted_at IS NULL"],
    ["assign_beds", "warn", "Patients waiting for a bed", "/staff/beds", "SELECT count(*) n FROM encounters e WHERE e.status = 'Open' AND e.encounter_type = 'Inpatient' AND e.deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM bed_assignments b WHERE b.encounter_id = e.encounter_id AND released_at IS NULL)"],
    ["create_appointments", undefined, "Appointments today", "/staff/appointments", "SELECT count(*) n FROM appointments WHERE appt_datetime::date = current_date AND status = 'Scheduled'"],
    ["create_appointments", undefined, "Appointment requests to answer", "/staff/requests", "SELECT count(*) n FROM appointment_requests WHERE status = 'New'"],
    ["create_encounters", "warn", "My patients in the video waiting room", "/staff/appointments", "SELECT count(*) n FROM v_video WHERE provider_id = $1 AND state = 'Waiting'", true],
    ["update_lab_results", undefined, "Lab orders to finish", "/staff/labs", "SELECT count(*) n FROM lab_orders WHERE status IN ('Pending','Ordered','Collected')"],
    ["perform_imaging", undefined, "Scans to do", "/staff/imaging", "SELECT count(*) n FROM imaging_orders WHERE status IN ('Ordered','Scheduled')"],
    ["dispense_medications", undefined, "Prescriptions to dispense", "/staff/pharmacy", "SELECT count(*) n FROM prescriptions p WHERE status = 'Active' AND (end_date IS NULL OR end_date >= current_date) AND NOT EXISTS (SELECT 1 FROM medication_dispenses d WHERE d.prescription_id = p.prescription_id)"],
    ["manage_inventory", "warn", "Supplies running low", "/staff/inventory", "SELECT count(*) n FROM (SELECT 1 FROM inventory_items i LEFT JOIN inventory_stock s USING (item_id) GROUP BY i.item_id HAVING coalesce(sum(s.quantity_on_hand), 0) < i.reorder_level) x"],
    ["view_surgery", undefined, "Surgeries today", "/staff/surgery", "SELECT count(*) n FROM surgical_cases WHERE scheduled_start::date = current_date AND status IN ('Scheduled','In Progress')"],
    ["submit_claims", undefined, "Visits ready to bill", "/staff/billing?view=ready", "SELECT count(*) n FROM encounters e WHERE e.status = 'Closed' AND e.deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM claims c WHERE c.encounter_id = e.encounter_id) AND EXISTS (SELECT 1 FROM charges h WHERE h.encounter_id = e.encounter_id)"],
    ["submit_claims", "warn", "Denied claims", "/staff/billing?view=Denied", "SELECT count(*) n FROM claims WHERE claim_status = 'Denied'"],
    ["manage_prior_authorizations", undefined, "Approvals waiting on insurers", "/staff/billing?view=approvals", "SELECT count(*) n FROM prior_authorizations WHERE status = 'Pending'"],
    ["approve_timesheets", undefined, "Timesheets to approve", "/staff/people?view=timesheets", "SELECT count(*) n FROM timesheets WHERE approval_status = 'Pending'"],
    ["manage_employees", "warn", "Licenses that end within 90 days", "/staff/people?view=licenses", "SELECT count(*) n FROM employee_licenses l JOIN employees e USING (employee_id) WHERE l.status = 'Active' AND e.status = 'Active' AND expiration_date < current_date + 90"],
    ["process_payroll", undefined, "Payroll runs in draft", "/staff/people?view=payroll", "SELECT count(*) n FROM payroll WHERE status = 'Draft'"],
    ["review_safety_events", "warn", "Safety reports to review", "/staff/safety", "SELECT count(*) n FROM safety_events WHERE status <> 'Closed'"],
    ["manage_rooms", undefined, "Rooms out of service", "/staff/rooms", "SELECT count(*) n FROM rooms WHERE status = 'Maintenance'"],
    ["manage_research", undefined, "Studies open to new people", "/staff/research", "SELECT count(*) n FROM research_studies WHERE status = 'Recruiting'"],
    ["view_users", undefined, "Locked staff accounts", "/staff/users", "SELECT count(*) n FROM users WHERE account_status = 'Locked'"],
  ];
  const mine = defs.filter(([p, , l, , , mineOnly]) => me.perms.has(p) && !(mineOnly && !me.providerId && l.startsWith("My ")) && !(me.providerId && p === "record_vitals"));
  return Promise.all(mine.map(async ([, tone, label, href, sql, own]) => ({ label, href, tone, count: Number((await one(sql, own ? [me.providerId] : []))?.n ?? 0) })));
}
