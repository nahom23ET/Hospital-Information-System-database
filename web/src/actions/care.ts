"use server";
import { needProvider, Problem, staffAction, type Result } from "@/lib/action";
import { age, today } from "@/lib/format";
import { flagFor } from "@/lib/flag";
import { dangers } from "@/lib/vitals";

const SEX = ["F", "M", "Other"] as const;
const ROUTES = ["PO", "IV", "IM", "SubQ", "SL", "INH", "Topical"] as const;
const FREQ = ["Daily", "BID", "TID", "QID", "Nightly", "Q4H PRN", "Q6H PRN", "Q8H PRN", "Q6H", "Q8H"] as const;
type Db = Parameters<Parameters<typeof staffAction>[2]>[0];

async function openVisit(db: Db, id: number) {
  const v = await db.one("SELECT encounter_id, patient_id FROM encounters WHERE encounter_id = $1 AND status = 'Open' AND deleted_at IS NULL FOR SHARE", [id]);
  if (!v) throw new Problem("This visit is closed");
  return v;
}

// ---------- patients ----------
export async function createPatient(_: Result, fd: FormData) {
  return staffAction("create_patients", fd, async (db, f) => {
    const first = f.text("first", "First name", 100), last = f.text("last", "Last name", 100), dob = f.date("dob", "Date of birth");
    if (dob > today()) throw new Problem("The date of birth is in the future");
    const same = await db.one("SELECT mrn FROM patients WHERE lower(first_name) = lower($1) AND lower(last_name) = lower($2) AND dob = $3 AND deleted_at IS NULL", [first, last, dob]);
    if (same) throw new Problem(`This patient is already registered as ${same.mrn}`);
    await db.q("SELECT pg_advisory_xact_lock(4242)");
    const p = await db.one(
      `INSERT INTO patients (mrn, first_name, last_name, dob, sex, phone, preferred_language, updated_at)
       SELECT 'MRN' || lpad((max(substring(mrn FROM '^MRN(\\d+)$')::int) + 1)::text, 3, '0'), $1, $2, $3, $4, $5, $6, localtimestamp FROM patients RETURNING patient_id`,
      [first, last, dob, f.pick("sex", SEX, "Sex"), f.opt("phone", 50), f.pick("language", ["English", "Spanish", "French", "Other"] as const, "Language")]);
    const plan = f.optId("insurance");
    if (plan) await db.q("INSERT INTO patient_insurance (patient_id, insurance_id, policy_number, is_primary, effective_date) VALUES ($1, $2, $3, true, current_date)", [p!.patient_id, plan, f.text("policy", "Policy number", 100)]);
    const request = f.optId("request");
    if (f.opt("walkin")) return { go: `/staff/waiting/new?patient=${p!.patient_id}` };
    return { go: request ? `/staff/appointments/new?request=${request}&patient=${p!.patient_id}` : `/staff/patients/${p!.patient_id}` };
  });
}

export async function updatePatient(_: Result, fd: FormData) {
  return staffAction("edit_patients", fd, async (db, f) => {
    await db.q("UPDATE patients SET first_name = $2, last_name = $3, preferred_name = $4, pronouns = $5, phone = $6, updated_at = localtimestamp WHERE patient_id = $1",
      [f.id("patient"), f.text("first", "First name", 100), f.text("last", "Last name", 100), f.opt("preferred", 100), f.opt("pronouns", 50), f.opt("phone", 50)]);
    return "Patient details saved";
  });
}

export async function addAllergy(_: Result, fd: FormData) {
  return staffAction("create_clinical_notes", fd, async (db, f, me) => {
    const patient = f.id("patient"), allergy = f.id("allergy", "Allergy");
    if (await db.one("SELECT 1 FROM patient_allergies WHERE patient_id = $1 AND allergy_id = $2 AND status = 'Active'", [patient, allergy])) throw new Problem("This allergy is already on the chart");
    await db.q("INSERT INTO patient_allergies (patient_id, allergy_id, recorded_by_provider_id, reaction, severity, noted_date, status) VALUES ($1, $2, $3, $4, $5, current_date, 'Active')",
      [patient, allergy, me.providerId, f.opt("reaction", 255), f.pick("severity", ["Mild", "Moderate", "Severe"] as const, "How serious")]);
    return "Allergy added. Current medications were checked again";
  });
}
export async function endAllergy(_: Result, fd: FormData) {
  return staffAction("create_clinical_notes", fd, async (db, f) => {
    await db.q("UPDATE patient_allergies SET status = 'Inactive' WHERE patient_allergy_id = $1", [f.id("id")]);
    return "Allergy removed from the active list";
  });
}
export async function addProblem(_: Result, fd: FormData) {
  return staffAction("add_diagnoses", fd, async (db, f, me) => {
    const code = f.text("code", "Condition", 20);
    await db.q("INSERT INTO patient_problems (patient_id, icd10_code, problem_name, status, onset_date, recorded_by_provider_id) SELECT $1, icd10_code, description, 'Active', $3, $4 FROM icd10_codes WHERE icd10_code = $2", [f.id("patient"), code, f.optDate("since"), me.providerId]);
    return "Condition added";
  });
}

// ---------- visits ----------
export async function admit(_: Result, fd: FormData) {
  return staffAction("create_encounters", fd, async (db, f, me) => {
    const patient = f.id("patient");
    if (await db.one("SELECT 1 FROM encounters WHERE patient_id = $1 AND status = 'Open' AND deleted_at IS NULL", [patient])) throw new Problem("This patient already has an open visit");
    const e = await db.one("INSERT INTO encounters (patient_id, department_id, attending_provider_id, encounter_type, admit_datetime, status) VALUES ($1, $2, $3, $4, localtimestamp, 'Open') RETURNING encounter_id",
      [patient, f.id("department", "Department"), f.optId("provider") ?? me.providerId, f.pick("type", ["Outpatient", "Inpatient", "ER"] as const, "Type of visit")]);
    return { go: `/staff/visits/${e!.encounter_id}` };
  });
}
export async function closeVisit(_: Result, fd: FormData) {
  return staffAction("close_encounters", fd, async (db, f, me) => {
    const v = await openVisit(db, f.id("visit"));
    const provider = needProvider(me);
    const busy = await db.one("SELECT 1 FROM surgical_cases WHERE encounter_id = $1 AND status = 'In Progress'", [v.encounter_id]);
    if (busy) throw new Problem("A surgery is in progress for this visit");
    await db.q("DELETE FROM discharge_notes WHERE encounter_id = $1 AND discharge_status = 'Draft'", [v.encounter_id]);
    await db.q(`INSERT INTO discharge_notes (encounter_id, patient_id, provider_id, discharge_diagnosis, instructions, follow_up_date, return_precautions, discharge_status, signed_at)
                VALUES ($1, $2, $3, $4, $5, $6, $7, 'Final', localtimestamp) ON CONFLICT (encounter_id) DO UPDATE SET instructions = excluded.instructions, follow_up_date = excluded.follow_up_date, return_precautions = excluded.return_precautions`,
      [v.encounter_id, v.patient_id, provider, f.opt("diagnosis", 255), f.text("instructions", "What to do at home"), f.optDate("followup"), f.opt("precautions")]);
    await db.q("UPDATE encounters SET status = 'Closed', discharge_disposition = $2 WHERE encounter_id = $1", [v.encounter_id, f.pick("to", ["Home", "Home with care", "Rehabilitation", "Another hospital", "Left against advice"] as const, "Going to")]);
    return "Visit closed. The bed is free and the summary is in the patient's portal";
  });
}
export async function recordVitals(_: Result, fd: FormData) {
  return staffAction("record_vitals", fd, async (db, f, me) => {
    // Vital signs belong to an open visit, or to a check-in when the doctor has not started the visit yet.
    const checkin = f.optId("checkin");
    const c = checkin ? await db.one("SELECT c.patient_id, c.status, c.triage_level FROM check_ins c WHERE checkin_id = $1 FOR UPDATE", [checkin]) : undefined;
    if (checkin && (!c || c.status === "Left")) throw new Problem("This patient is no longer waiting");
    const started = checkin ? await db.one("SELECT encounter_id FROM encounters WHERE checkin_id = $1 AND deleted_at IS NULL", [checkin]) : undefined;
    const v = started ? await openVisit(db, started.encounter_id) : checkin ? { encounter_id: null, patient_id: c!.patient_id } : await openVisit(db, f.id("visit"));
    const kg = f.optNum("weight", "Weight", 0.3, 500), cm = f.optNum("height", "Height", 20, 260);
    const vals = [f.optNum("temp", "Temperature", 25, 45), f.optNum("hr", "Heart rate", 0, 300), f.optNum("rr", "Breathing rate", 0, 100), f.optNum("sys", "Upper pressure", 30, 300), f.optNum("dia", "Lower pressure", 10, 200), f.optNum("spo2", "Oxygen", 0, 100), kg, cm];
    if (vals.every((x) => x === null)) throw new Problem("Enter at least one measurement");
    if ((vals[3] === null) !== (vals[4] === null)) throw new Problem("Enter both blood pressure numbers");
    if (vals[3] !== null && vals[3] <= vals[4]!) throw new Problem("The upper pressure must be higher than the lower one");
    const saved = await db.one(`INSERT INTO vital_signs (encounter_id, checkin_id, recorded_by_employee_id, temperature, heart_rate, respiratory_rate, systolic_bp, diastolic_bp, oxygen_saturation, weight_kg, height_cm, bmi, recorded_at)
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, localtimestamp) RETURNING *`, [v.encounter_id, checkin, me.employeeId, ...vals, kg && cm ? Math.min(Math.round((kg / (cm / 100) ** 2) * 100) / 100, 999) : null]);
    const p = await db.one("SELECT dob FROM patients WHERE patient_id = $1", [v.patient_id]);
    const danger = dangers(saved!, age(p!.dob));
    if (!checkin) return danger.length ? `Vital signs saved. Tell the doctor now: ${danger.join(", ")}` : "Vital signs saved";
    await db.q("UPDATE check_ins SET triage_level = $2 WHERE checkin_id = $1", [checkin, danger.length ? "High" : f.pick("triage", ["Low", "Medium", "High"] as const, "How urgent")]);
    return danger.length ? `Saved and marked as high urgency: ${danger.join(", ")}. Tell the doctor now` : "Vital signs saved. The doctor can see them now";
  });
}
export async function writeNote(_: Result, fd: FormData) {
  return staffAction("create_clinical_notes", fd, async (db, f, me) => {
    const visit = f.id("visit");
    const v = await db.one("SELECT attending_provider_id FROM encounters WHERE encounter_id = $1 AND deleted_at IS NULL", [visit]);
    const author = me.providerId ?? v?.attending_provider_id;
    if (!author) throw new Problem("This visit has no doctor yet, so a note can't be filed");
    // Only a provider can sign. A nurse's note goes to the visit's doctor as a draft.
    const sign = me.providerId !== null && f.has("sign");
    const text = f.text("text", "Note", 10000) + (me.providerId ? "" : `\n\nWritten by ${me.name}, ${me.position}`);
    await db.q("INSERT INTO clinical_notes (provider_id, encounter_id, note_type_id, note_title, note_text, note_status, created_at, signed_at) VALUES ($1, $2, $3, $4, $5, $6, localtimestamp, CASE WHEN $6 = 'Signed' THEN localtimestamp END)",
      [author, visit, f.id("type", "Kind of note"), f.opt("title", 150), text, sign ? "Signed" : "Draft"]);
    return sign ? "Note signed" : me.providerId ? "Draft saved" : "Note sent to the doctor to sign";
  });
}
export async function signNote(_: Result, fd: FormData) {
  return staffAction("sign_clinical_notes", fd, async (db, f, me) => {
    const r = await db.one("UPDATE clinical_notes SET note_status = 'Signed', signed_at = localtimestamp WHERE note_id = $1 AND provider_id = $2 AND note_status = 'Draft' RETURNING 1", [f.id("id"), needProvider(me)]);
    if (!r) throw new Problem("Only the author can sign this note");
    return "Note signed";
  });
}
export async function amendNote(_: Result, fd: FormData) {
  return staffAction("edit_clinical_notes", fd, async (db, f, me) => {
    const provider = needProvider(me), id = f.id("id"), text = f.text("text", "Note", 10000);
    const n = await db.one("SELECT note_text, note_status FROM clinical_notes WHERE note_id = $1 AND provider_id = $2 FOR UPDATE", [id, provider]);
    if (!n) throw new Problem("Only the author can change this note");
    if (n.note_status !== "Draft") await db.q("INSERT INTO clinical_note_amendments (note_id, amended_by_provider_id, amended_at, reason, previous_text, new_text) VALUES ($1, $2, localtimestamp, $3, $4, $5)", [id, provider, f.text("reason", "Reason for the change", 255), n.note_text, text]);
    await db.q("UPDATE clinical_notes SET note_text = $2 WHERE note_id = $1", [id, text]);
    return "Note changed. The earlier wording is kept";
  });
}
export async function addDiagnosis(_: Result, fd: FormData) {
  return staffAction("add_diagnoses", fd, async (db, f, me) => {
    await db.q("INSERT INTO diagnoses (encounter_id, icd10_code, description, diagnosis_type, diagnosed_by_provider_id, diagnosed_datetime) SELECT $1, icd10_code, description, $3, $4, localtimestamp FROM icd10_codes WHERE icd10_code = $2",
      [f.id("visit"), f.text("code", "Diagnosis", 20), f.pick("type", ["Admitting", "Working", "Final", "Discharge"] as const, "Type"), me.providerId]);
    return "Diagnosis added";
  });
}
export async function addProcedure(_: Result, fd: FormData) {
  return staffAction("add_procedures", fd, async (db, f, me) => {
    const [code, ...rest] = f.text("procedure", "Procedure", 300).split("|");
    await db.q("INSERT INTO procedures (encounter_id, performed_by_provider_id, cpt_code, description, procedure_datetime) VALUES ($1, $2, $3, $4, localtimestamp)", [f.id("visit"), me.providerId, code, rest.join("|") || code]);
    return "Procedure added and charged";
  });
}
export async function refer(_: Result, fd: FormData) {
  return staffAction("prescribe_medications", fd, async (db, f, me) => {
    const to = f.id("to", "Refer to");
    await db.q("INSERT INTO referrals (encounter_id, referring_provider_id, referred_to_provider_id, referred_to_specialty, reason, referral_date, priority, status) SELECT $1, $2, provider_id, specialty, $4, current_date, $5, 'Pending' FROM v_provider WHERE provider_id = $3",
      [f.id("visit"), needProvider(me), to, f.text("reason", "Reason", 1000), f.pick("priority", ["Routine", "Urgent", "STAT"] as const, "How soon")]);
    return "Referral sent";
  });
}

// ---------- medications ----------
/** Stops the save when the drug has a serious conflict, unless the prescriber says why it is still right. */
async function safety(db: Db, patient: number, med: number, reason: string | null) {
  const found = await db.q("SELECT severity, message FROM medication_findings($1, $2, NULL, NULL) WHERE severity IN ('Contraindicated', 'Major')", [patient, med]);
  if (found.length && !reason) throw new Problem(`Safety check: ${found.map((x) => x.message).join(" ")} Choose another drug, or write under "Reason to go ahead" why it is still right.`);
}
const override = (db: Db, column: "med_order_id" | "prescription_id", id: number, provider: number, reason: string | null) =>
  reason ? db.q(`UPDATE clinical_alerts SET status = 'Overridden', reviewed_by_provider_id = $2, reviewed_at = localtimestamp, override_reason = $3 WHERE ${column} = $1 AND status = 'Open'`, [id, provider, reason]) : null;

export async function prescribe(_: Result, fd: FormData) {
  return staffAction("prescribe_medications", fd, async (db, f, me) => {
    const provider = needProvider(me), visit = f.id("visit"), med = f.id("medication", "Medication"), reason = f.opt("reason", 255);
    const v = await db.one("SELECT patient_id FROM encounters WHERE encounter_id = $1 AND deleted_at IS NULL", [visit]);
    if (!v) throw new Problem("Choose a visit");
    await safety(db, v.patient_id, med, reason);
    const r = await db.one(`INSERT INTO prescriptions (encounter_id, patient_id, provider_id, medication_id, dose, route, frequency, quantity, refills, prescribed_date, start_date, end_date, instructions, status)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, localtimestamp, current_date, $10, $11, 'Active') RETURNING prescription_id`,
      [visit, v.patient_id, provider, med, f.text("dose", "Dose", 50), f.pick("route", ROUTES, "How it is given"), f.pick("frequency", FREQ, "How often"), f.text("quantity", "Quantity", 50), f.num("refills", "Refills", 0, 12), f.optDate("until"), f.opt("instructions", 1000)]);
    await override(db, "prescription_id", r!.prescription_id, provider, reason);
    return "Prescribed. The pharmacy can see it now";
  });
}
export async function endPrescription(_: Result, fd: FormData) {
  return staffAction("prescribe_medications", fd, async (db, f) => {
    await db.q("UPDATE prescriptions SET status = 'Stopped', end_date = greatest(current_date, start_date) WHERE prescription_id = $1 AND status = 'Active'", [f.id("id")]);
    return "Prescription stopped";
  });
}
export async function orderMedication(_: Result, fd: FormData) {
  return staffAction("prescribe_medications", fd, async (db, f, me) => {
    const provider = needProvider(me), v = await openVisit(db, f.id("visit")), med = f.id("medication", "Medication"), reason = f.opt("reason", 255);
    await safety(db, v.patient_id, med, reason);
    const r = await db.one("INSERT INTO medication_orders (encounter_id, ordered_by_provider_id, medication_id, dose, route, frequency, start_datetime, status) VALUES ($1, $2, $3, $4, $5, $6, localtimestamp(0), 'Active') RETURNING med_order_id",
      [v.encounter_id, provider, med, f.text("dose", "Dose", 50), f.pick("route", ROUTES, "How it is given"), f.pick("frequency", FREQ, "How often")]);
    await override(db, "med_order_id", r!.med_order_id, provider, reason);
    return "Ordered. The nurses can see it now";
  });
}
export async function changeOrder(_: Result, fd: FormData) {
  return staffAction("prescribe_medications", fd, async (db, f) => {
    const to = f.pick("to", ["Stopped", "OnHold", "Active"] as const);
    const r = await db.one("UPDATE medication_orders SET status = $2, end_datetime = CASE WHEN $2 = 'Stopped' THEN greatest(localtimestamp, start_datetime) END WHERE med_order_id = $1 AND status IN ('Active', 'OnHold') RETURNING 1", [f.id("id"), to]);
    if (!r) throw new Problem("This order has already ended");
    return { Stopped: "Order stopped", OnHold: "Order put on hold", Active: "Order is active again" }[to];
  });
}
export async function reviewAlert(_: Result, fd: FormData) {
  return staffAction("override_clinical_alerts", fd, async (db, f, me) => {
    const r = await db.one("UPDATE clinical_alerts SET status = 'Overridden', reviewed_by_provider_id = $2, reviewed_at = localtimestamp, override_reason = $3 WHERE alert_id = $1 AND status = 'Open' RETURNING 1", [f.id("id"), needProvider(me), f.text("reason", "Reason", 255)]);
    if (!r) throw new Problem("Someone has already reviewed this alert");
    return "Alert reviewed. The medication can be given";
  });
}
export async function recordDose(_: Result, fd: FormData) {
  return staffAction("administer_medications", fd, async (db, f, me) => {
    const order = f.id("order"), status = f.pick("status", ["Given", "Held", "Refused", "Missed"] as const, "What happened");
    const o = await db.one("SELECT dose, route FROM medication_orders WHERE med_order_id = $1 FOR UPDATE", [order]);
    if (!o) throw new Problem("This order no longer exists");
    const witness = f.optId("witness");
    if (witness === me.employeeId) throw new Problem("The second checker must be someone else");
    if (status === "Given" && (await db.one("SELECT 1 FROM medication_administrations WHERE med_order_id = $1 AND status = 'Given' AND administered_at > localtimestamp - interval '30 minutes'", [order]))) throw new Problem("A dose was already recorded in the last 30 minutes");
    await db.q(`INSERT INTO medication_administrations (med_order_id, scheduled_at, status, administered_at, dose_given, route, administered_by_employee_id, witness_employee_id, reason)
                VALUES ($1, localtimestamp(0), $2, CASE WHEN $2 = 'Given' THEN localtimestamp(0) END, CASE WHEN $2 = 'Given' THEN $3 END, $4, $5, $6, $7)`,
      [order, status, o.dose, o.route, me.employeeId, witness, status === "Given" ? f.opt("reason", 255) : f.text("reason", "Reason", 255)]);
    return status === "Given" ? "Dose recorded" : `Recorded as ${status.toLowerCase()}`;
  });
}

// ---------- labs and scans ----------
export async function orderLab(_: Result, fd: FormData) {
  return staffAction("order_labs", fd, async (db, f, me) => {
    const v = await openVisit(db, f.id("visit"));
    const tests = [...new Set(fd.getAll("tests").map(String))].filter((x) => /^\d{1,9}$/.test(x));
    if (!tests.length) throw new Problem("Choose at least one test");
    const o = await db.one("INSERT INTO lab_orders (encounter_id, ordered_by_provider_id, order_datetime, status) VALUES ($1, $2, localtimestamp, 'Ordered') RETURNING lab_order_id", [v.encounter_id, needProvider(me)]);
    await db.q("INSERT INTO lab_order_items (lab_order_id, lab_test_id) SELECT $1, unnest($2::int[])", [o!.lab_order_id, tests]);
    return "Lab tests ordered";
  });
}
export async function collectSample(_: Result, fd: FormData) {
  return staffAction("update_lab_results", fd, async (db, f, me) => {
    const o = await db.one("UPDATE lab_orders SET status = 'Collected', updated_at = localtimestamp WHERE lab_order_id = $1 AND status IN ('Pending', 'Ordered') RETURNING encounter_id", [f.id("order")]);
    if (!o) throw new Problem("This sample was already collected");
    await db.q("INSERT INTO specimens (barcode, encounter_id, lab_order_id, specimen_type, collected_by_employee_id, collected_at, status) VALUES ($1, $2, $3, $4, $5, localtimestamp, 'Collected')",
      [`SP-${f.id("order")}-${Date.now().toString(36).toUpperCase()}`, o.encounter_id, f.id("order"), f.pick("kind", ["Blood", "Urine", "Swab", "Other"] as const, "Sample"), me.employeeId]);
    return "Sample collected";
  });
}
export async function enterResults(_: Result, fd: FormData) {
  return staffAction("update_lab_results", fd, async (db, f) => {
    const order = f.id("order");
    const items = await db.q(`SELECT i.lab_test_id, t.test_name, t.reference_range FROM lab_order_items i JOIN lab_tests t USING (lab_test_id) JOIN lab_orders o USING (lab_order_id)
      WHERE lab_order_id = $1 AND o.status = 'Collected' AND NOT EXISTS (SELECT 1 FROM lab_results r WHERE r.lab_order_id = i.lab_order_id AND r.lab_test_id = i.lab_test_id) ORDER BY 1`, [order]);
    if (!items.length) throw new Problem("Collect the sample first");
    let n = 0;
    for (const i of items) {
      const value = f.opt(`t${i.lab_test_id}`, 50);
      if (!value) continue;
      const flag = flagFor(value, i.reference_range);
      await db.q("INSERT INTO lab_results (lab_order_id, lab_test_id, result_value, result_datetime, flag) VALUES ($1, $2, $3, localtimestamp, $4)", [order, i.lab_test_id, value, flag]);
      n++;
    }
    if (!n) throw new Problem("Enter at least one result");
    if (n === items.length) await db.q("UPDATE lab_orders SET status = 'Resulted', updated_at = localtimestamp WHERE lab_order_id = $1", [order]);
    return n === items.length ? "Results sent to the doctor and the patient" : `${n} of ${items.length} results saved`;
  });
}
export async function orderScan(_: Result, fd: FormData) {
  return staffAction("order_imaging", fd, async (db, f, me) => {
    const v = await openVisit(db, f.id("visit"));
    const o = await db.one("INSERT INTO imaging_orders (encounter_id, imaging_procedure_id, ordered_by_provider_id, priority, reason, status, ordered_at) VALUES ($1, $2, $3, $4, $5, 'Ordered', localtimestamp) RETURNING imaging_order_id",
      [v.encounter_id, f.id("scan", "Scan"), needProvider(me), f.pick("priority", ["Routine", "Urgent", "STAT"] as const, "How soon"), f.text("reason", "Reason", 255)]);
    const a = await db.one("SELECT message FROM clinical_alerts WHERE imaging_order_id = $1 AND status = 'Open'", [o!.imaging_order_id]);
    return a ? `Ordered with a safety alert: ${a.message}` : "Scan ordered";
  });
}
export async function performScan(_: Result, fd: FormData) {
  return staffAction("perform_imaging", fd, async (db, f, me) => {
    const order = f.id("order");
    if (await db.one("SELECT 1 FROM imaging_studies WHERE imaging_order_id = $1", [order])) throw new Problem("This scan was already done");
    await db.q("INSERT INTO imaging_studies (imaging_order_id, accession_number, technologist_employee_id, performed_at, image_count) VALUES ($1, $2, $3, localtimestamp, $4)", [order, `ACC-${order}-${Date.now().toString(36).toUpperCase()}`, me.employeeId, f.num("images", "Number of images", 1, 5000)]);
    return "Scan done. It is ready for a doctor to read";
  });
}
export async function cancelScan(_: Result, fd: FormData) {
  return staffAction("perform_imaging", fd, async (db, f) => {
    if (!(await db.one("UPDATE imaging_orders SET status = 'Cancelled' WHERE imaging_order_id = $1 AND status IN ('Ordered', 'Scheduled') RETURNING 1", [f.id("order")]))) throw new Problem("This scan can no longer be cancelled");
    return "Scan cancelled";
  });
}
export async function reportScan(_: Result, fd: FormData) {
  return staffAction("read_imaging", fd, async (db, f, me) => {
    const study = f.id("study"), critical = f.has("critical");
    const s = await db.one("SELECT o.ordered_by_provider_id FROM imaging_studies s JOIN imaging_orders o USING (imaging_order_id) WHERE s.imaging_study_id = $1 AND NOT EXISTS (SELECT 1 FROM imaging_reports r WHERE r.imaging_study_id = s.imaging_study_id)", [study]);
    if (!s) throw new Problem("This scan already has a report");
    await db.q(`INSERT INTO imaging_reports (imaging_study_id, radiologist_provider_id, findings, impression, status, is_critical, critical_notified_provider_id, critical_notified_at, reported_at)
                VALUES ($1, $2, $3, $4, 'Final', $5, $6, CASE WHEN $5 THEN localtimestamp END, localtimestamp)`, [study, needProvider(me), f.text("findings", "What you see", 5000), f.text("impression", "Conclusion", 2000), critical, critical ? s.ordered_by_provider_id : null]);
    return "Report finished";
  });
}

// ---------- messages ----------
export async function replyToPatient(_: Result, fd: FormData) {
  return staffAction("send_patient_messages", fd, async (db, f, me) => {
    const patient = f.id("patient"), provider = f.id("provider");
    if (me.providerId && me.providerId !== provider) throw new Problem("This conversation belongs to another doctor");
    if (!(await db.one("SELECT 1 FROM patient_messages WHERE patient_id = $1 AND provider_id = $2 LIMIT 1", [patient, provider])) && !me.providerId) throw new Problem("Only a doctor can start a new conversation");
    const body = f.text("body", "Message", 3000) + (me.providerId ? "" : `\n\n${me.name}, ${me.position}, for your doctor`);
    await db.q("INSERT INTO patient_messages (patient_id, provider_id, sent_by, subject, body, sent_at) VALUES ($1, $2, 'Provider', $3, $4, localtimestamp)", [patient, provider, f.opt("subject", 150), body]);
    await db.q("UPDATE patient_messages SET read_at = localtimestamp WHERE patient_id = $1 AND provider_id = $2 AND sent_by = 'Patient' AND read_at IS NULL", [patient, provider]);
    return "Message sent";
  });
}
