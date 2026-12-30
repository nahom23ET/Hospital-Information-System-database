"use server";
import { needProvider, Problem, staffAction, type Result } from "@/lib/action";
import { WALK_IN } from "@/lib/waiting";
import { isDemoAccount } from "@/lib/demo-accounts";

const PROTECTED = "This is one of the shared demo sign-ins, so it can't be changed. Try another person";

// ---------- appointments ----------
export async function bookFor(_: Result, fd: FormData) {
  return staffAction("create_appointments", fd, async (db, f, me) => {
    const at = f.date("at", "Time");
    const a = await db.one("SELECT book_appointment($1, $2, $3, 30) AS id", [f.id("patient", "Patient"), f.id("provider", "Doctor"), at]);
    if (f.opt("kind") === "Video") await db.q("INSERT INTO telehealth_sessions (appointment_id, platform, patient_state, outcome) VALUES ($1, 'Video visit', 'IN', 'Scheduled')", [a!.id]);
    const request = f.optId("request");
    if (request) {
      const r = await db.one("UPDATE appointment_requests SET status = 'Booked', appointment_id = $2, handled_by_user_id = $3, handled_at = localtimestamp WHERE request_id = $1 AND status = 'New' RETURNING 1", [request, a!.id, me.userId]);
      if (!r) throw new Problem("Someone already answered this request");
      return { go: "/staff/requests?view=done" };
    }
    return { go: `/staff/appointments?date=${at.slice(0, 10)}` };
  });
}
export async function closeRequest(_: Result, fd: FormData) {
  return staffAction("create_appointments", fd, async (db, f, me) => {
    const r = await db.one("UPDATE appointment_requests SET status = 'Closed', handled_note = $2, handled_by_user_id = $3, handled_at = localtimestamp WHERE request_id = $1 AND status = 'New' RETURNING 1", [f.id("id"), f.text("note", "What happened", 255), me.userId]);
    if (!r) throw new Problem("Someone already answered this request");
    return "Request closed";
  });
}
export async function startVideo(_: Result, fd: FormData) {
  return staffAction("create_encounters", fd, async (db, f, me) => {
    const id = f.id("id");
    if (me.providerId && !(await db.one("SELECT 1 FROM v_video WHERE appointment_id = $1 AND provider_id = $2", [id, me.providerId]))) throw new Problem("This visit is with another doctor");
    needProvider(me);
    await db.one("SELECT start_video($1)", [id]);
    return "The visit has started";
  });
}
export async function endVideo(_: Result, fd: FormData) {
  return staffAction("create_encounters", fd, async (db, f, me) => {
    const r = await db.one("UPDATE telehealth_sessions t SET ended_at = localtimestamp, outcome = 'Completed' FROM appointments a WHERE a.appointment_id = t.appointment_id AND t.appointment_id = $1 AND a.provider_id = $2 AND t.started_at IS NOT NULL AND t.ended_at IS NULL RETURNING 1", [f.id("id"), needProvider(me)]);
    if (!r) throw new Problem("This visit is not running");
    return "The visit has ended";
  });
}
export async function grantAccess(_: Result, fd: FormData) {
  return staffAction("edit_patients", fd, async (db, f, me) => {
    if (!f.has("checked")) throw new Problem("Check the person's papers first, then tick the box");
    await db.one("SELECT grant_proxy($1, $2, $3, $4)", [f.text("username", "Portal username", 100), f.id("patient"), f.pick("relationship", ["Parent", "Legal guardian", "Spouse or partner", "Adult child", "Other caregiver"] as const, "Relationship"), me.userId]);
    return "Access given";
  });
}
export async function removeAccess(_: Result, fd: FormData) {
  return staffAction("edit_patients", fd, async (db, f) => {
    if (!(await db.one("UPDATE patient_proxies SET ended_at = localtimestamp WHERE proxy_id = $1 AND ended_at IS NULL RETURNING 1", [f.id("id")]))) throw new Problem("This access has already ended");
    return "Access removed";
  });
}
export async function cancelFor(_: Result, fd: FormData) {
  return staffAction("cancel_appointments", fd, async (db, f, me) => {
    const to = f.pick("to", ["Cancelled", "NoShow"] as const);
    const r = await db.one("UPDATE appointments SET status = $2, cancelled_by_user_id = CASE WHEN $2 = 'Cancelled' THEN $3::int END, cancelled_at = CASE WHEN $2 = 'Cancelled' THEN localtimestamp END, cancel_reason = $4 WHERE appointment_id = $1 AND status = 'Scheduled' RETURNING 1", [f.id("id"), to, me.userId, f.opt("reason", 255)]);
    if (!r) throw new Problem("This appointment has already changed. Reload the page");
    return to === "Cancelled" ? "Appointment cancelled" : "Marked as did not come";
  });
}
export async function checkIn(_: Result, fd: FormData) {
  return staffAction("edit_appointments", fd, async (db, f) => {
    const id = f.id("id");
    await db.one("SELECT 1 FROM appointments WHERE appointment_id = $1 FOR UPDATE", [id]);
    if (await db.one("SELECT 1 FROM check_ins WHERE appointment_id = $1", [id])) throw new Problem("This patient is already checked in");
    const r = await db.one("INSERT INTO check_ins (patient_id, appointment_id, method, status, triage_level, symptoms) SELECT patient_id, appointment_id, 'FrontDesk', 'Waiting', $2, $3 FROM appointments WHERE appointment_id = $1 AND status = 'Scheduled' RETURNING 1", [id, f.pick("triage", ["Low", "Medium", "High"] as const, "How urgent"), f.opt("symptoms", 1000)]);
    if (!r) throw new Problem("This appointment is not open");
    return "Patient checked in";
  });
}
export async function checkInWalkIn(_: Result, fd: FormData) {
  return staffAction("edit_patients", fd, async (db, f) => {
    const patient = f.id("patient", "Patient"), department = f.id("department", "Where");
    if (!(await db.one("SELECT 1 FROM patients WHERE patient_id = $1 AND deleted_at IS NULL FOR UPDATE", [patient]))) throw new Problem("No patient with this number");
    if (!(await db.one("SELECT 1 FROM departments WHERE department_id = $1 AND department_name = ANY ($2)", [department, WALK_IN]))) throw new Problem("This department does not take walk-ins");
    if (await db.one("SELECT 1 FROM encounters WHERE patient_id = $1 AND status = 'Open' AND deleted_at IS NULL", [patient])) throw new Problem("This patient already has an open visit");
    if (await db.one("SELECT 1 FROM v_waiting_room WHERE patient_id = $1 AND stage IN ('Nurse', 'Ready')", [patient])) throw new Problem("This patient is already in the waiting room");
    await db.q("INSERT INTO check_ins (patient_id, department_id, method, status, triage_level, symptoms) VALUES ($1, $2, 'FrontDesk', 'Waiting', $3, $4)", [patient, department, f.pick("triage", ["Low", "Medium", "High"] as const, "How urgent"), f.text("symptoms", "Why they came", 1000)]);
    return { go: "/staff/waiting" };
  });
}
export async function leaveWaiting(_: Result, fd: FormData) {
  return staffAction("edit_patients", fd, async (db, f) => {
    const id = f.id("checkin");
    await db.one("SELECT 1 FROM check_ins WHERE checkin_id = $1 FOR UPDATE", [id]);
    if (!(await db.one("SELECT 1 FROM v_waiting_room WHERE checkin_id = $1 AND stage IN ('Nurse', 'Ready')", [id]))) throw new Problem("This patient is no longer waiting");
    await db.q("UPDATE check_ins SET status = 'Left' WHERE checkin_id = $1", [id]);
    return "Taken off the list";
  });
}
/** The doctor takes a waiting patient. The nurse's measurements move into the new visit. */
export async function seePatient(_: Result, fd: FormData) {
  return staffAction("create_encounters", fd, async (db, f, me) => {
    const id = f.id("checkin"), doctor = needProvider(me);
    await db.one("SELECT 1 FROM check_ins WHERE checkin_id = $1 FOR UPDATE", [id]);
    const w = await db.one("SELECT w.*, d.department_name FROM v_waiting_room w LEFT JOIN departments d USING (department_id) WHERE checkin_id = $1", [id]);
    if (!w || !["Nurse", "Ready"].includes(w.stage)) throw new Problem("Someone else already took this patient, or the patient left");
    if (w.provider_id && w.provider_id !== doctor) throw new Problem("This patient has an appointment with another doctor");
    const v = await db.one("SELECT start_visit($1, $2, $3, $4) AS id", [id, w.department_name === "Emergency" ? "ER" : "Outpatient", f.optId("room"), doctor]);
    await db.q("UPDATE check_ins SET status = 'In Progress' WHERE checkin_id = $1", [id]);
    return { go: `/staff/visits/${v!.id}` };
  });
}
export async function startVisit(_: Result, fd: FormData) {
  return staffAction("create_encounters", fd, async (db, f) => {
    const v = await db.one("SELECT start_visit($1, $2, $3) AS id", [f.id("checkin"), f.pick("type", ["Outpatient", "Inpatient", "ER"] as const, "Type of visit"), f.optId("room")]);
    await db.q("UPDATE check_ins SET status = 'In Progress' WHERE checkin_id = $1", [f.id("checkin")]);
    return { go: `/staff/visits/${v!.id}` };
  });
}

// ---------- beds and rooms ----------
export async function assignBed(_: Result, fd: FormData) {
  return staffAction("assign_beds", fd, async (db, f) => {
    await db.one("SELECT assign_bed($1, $2, $3)", [f.id("visit", "Patient"), f.id("bed", "Bed"), f.opt("reason", 255)]);
    return "Bed assigned";
  });
}
export async function setRoom(_: Result, fd: FormData) {
  return staffAction("manage_rooms", fd, async (db, f) => {
    const id = f.id("room"), to = f.pick("to", ["Maintenance", "Available"] as const);
    if (to === "Maintenance" && (await db.one("SELECT 1 FROM encounters WHERE room_id = $1 AND status = 'Open' AND deleted_at IS NULL", [id]))) throw new Problem("Someone is using this room");
    await db.q("UPDATE rooms SET status = $2 WHERE room_id = $1", [id, to]);
    await db.q("UPDATE beds SET status = $2 WHERE room_id = $1 AND status <> 'Occupied'", [id, to]);
    return to === "Available" ? "Room is ready to use" : "Room taken out of service";
  });
}

// ---------- surgery and blood ----------
export async function bookSurgery(_: Result, fd: FormData) {
  return staffAction("manage_surgery_schedule", fd, async (db, f) => {
    const start = f.date("start", "Start"), minutes = f.num("minutes", "Length in minutes", 15, 900);
    if (start.length < 16) throw new Problem("Enter a start time");
    const ok = await db.one("SELECT $1::timestamp > localtimestamp AS ok", [start]);
    if (!ok!.ok) throw new Problem("Choose a time in the future");
    await db.q(`INSERT INTO surgical_cases (encounter_id, room_id, primary_surgeon_id, procedure_name, body_side, priority, scheduled_start, scheduled_end) VALUES ($1, $2, $3, $4, $5, $6, $7::timestamp, $7::timestamp + make_interval(mins => $8::int))`,
      [f.id("visit", "Patient"), f.id("room", "Operating room"), f.id("surgeon", "Surgeon"), f.text("procedure", "Surgery", 255), f.pick("side", ["Left", "Right", "Both", "Not applicable"] as const, "Side"), f.pick("priority", ["Elective", "Urgent", "Emergency"] as const, "Priority"), start, minutes]);
    return "Surgery booked";
  });
}
export async function surgeryStep(_: Result, fd: FormData) {
  return staffAction("manage_surgery_schedule", fd, async (db, f, me) => {
    const id = f.id("case"), step = f.pick("step", ["sign_in", "time_out", "start", "sign_out", "complete"] as const);
    await db.one("SELECT 1 FROM surgical_cases WHERE surgical_case_id = $1 FOR UPDATE", [id]);
    if (step === "sign_in") await db.q("INSERT INTO surgical_checklists (surgical_case_id, sign_in_at, sign_in_by_employee_id) VALUES ($1, localtimestamp, $2) ON CONFLICT (surgical_case_id) DO NOTHING", [id, me.employeeId]);
    if (step === "time_out") await db.q("UPDATE surgical_checklists SET time_out_at = localtimestamp, time_out_by_employee_id = $2 WHERE surgical_case_id = $1 AND time_out_at IS NULL", [id, me.employeeId]);
    if (step === "start") await db.q("UPDATE surgical_cases SET status = 'In Progress', actual_start = localtimestamp WHERE surgical_case_id = $1 AND status = 'Scheduled'", [id]);
    if (step === "sign_out") {
      if (!f.has("counts")) throw new Problem("Confirm that the instrument and sponge counts are right");
      await db.q("UPDATE surgical_checklists SET sign_out_at = localtimestamp, sign_out_by_employee_id = $2, counts_correct = true WHERE surgical_case_id = $1 AND sign_out_at IS NULL", [id, me.employeeId]);
    }
    if (step === "complete") await db.q("UPDATE surgical_cases SET status = 'Completed', actual_end = localtimestamp WHERE surgical_case_id = $1 AND status = 'In Progress'", [id]);
    return { sign_in: "Sign-in recorded", time_out: "Time-out recorded", start: "Surgery started", sign_out: "Sign-out recorded", complete: "Surgery finished" }[step];
  });
}
export async function cancelSurgery(_: Result, fd: FormData) {
  return staffAction("manage_surgery_schedule", fd, async (db, f) => {
    if (!(await db.one("UPDATE surgical_cases SET status = 'Cancelled', cancel_reason = $2 WHERE surgical_case_id = $1 AND status = 'Scheduled' RETURNING 1", [f.id("case"), f.text("reason", "Reason", 255)]))) throw new Problem("This surgery has already started or ended");
    return "Surgery cancelled";
  });
}
export async function giveBlood(_: Result, fd: FormData) {
  return staffAction("manage_blood_bank", fd, async (db, f, me) => {
    const visit = f.id("visit", "Patient"), second = f.id("second", "Second checker");
    if (second === me.employeeId) throw new Problem("The second checker must be someone else");
    const v = await db.one("SELECT attending_provider_id FROM encounters WHERE encounter_id = $1 AND status = 'Open'", [visit]);
    if (!v?.attending_provider_id) throw new Problem("This visit needs a doctor first");
    await db.q("INSERT INTO transfusions (encounter_id, blood_unit_id, ordered_by_provider_id, crossmatch_result, administered_by_employee_id, verified_by_employee_id, started_at) VALUES ($1, $2, $3, $4, $5, $6, localtimestamp)",
      [visit, f.id("unit"), v.attending_provider_id, f.pick("match", ["Compatible", "Emergency release", "Not required"] as const, "Match test"), me.employeeId, second]);
    return "Transfusion started";
  });
}

// ---------- pharmacy and supplies ----------
export async function dispense(_: Result, fd: FormData) {
  return staffAction("dispense_medications", fd, async (db, f, me) => {
    await db.q("INSERT INTO medication_dispenses (prescription_id, stock_id, quantity, dispensed_by_employee_id, dispensed_at) VALUES ($1, $2, $3, $4, localtimestamp)", [f.id("rx"), f.optId("stock"), f.num("quantity", "Quantity", 1, 1000), me.employeeId]);
    return "Dispensed. Stock is updated";
  });
}
export async function adjustStock(_: Result, fd: FormData) {
  return staffAction("manage_inventory", fd, async (db, f, me) => {
    const kind = f.pick("kind", ["Use", "Waste", "Adjustment"] as const, "What happened"), n = Math.trunc(f.num("change", "Amount", -100000, 100000));
    if (!n || (kind !== "Adjustment" && n < 0)) throw new Problem("Enter how many as a number above zero");
    await db.q("INSERT INTO inventory_transactions (stock_id, transaction_type, quantity_change, performed_by_employee_id, performed_at, notes) VALUES ($1, $2, $3, $4, localtimestamp, $5)", [f.id("stock"), kind, kind === "Adjustment" ? n : -n, me.employeeId, f.opt("notes", 255)]);
    return "Stock updated";
  });
}
export async function receiveGoods(_: Result, fd: FormData) {
  return staffAction("manage_inventory", fd, async (db, f, me) => {
    await db.one("SELECT receive_purchase_item($1, $2, $3, $4, $5)", [f.id("item"), Math.trunc(f.num("quantity", "Quantity", 1, 100000)), f.opt("lot", 50), f.optDate("expires"), me.employeeId]);
    return "Delivery added to stock";
  });
}

// ---------- billing ----------
export async function submitClaim(_: Result, fd: FormData) {
  return staffAction("submit_claims", fd, async (db, f) => {
    const c = await db.one("SELECT submit_claim($1, NULL) AS id", [f.id("visit")]);
    return { go: `/staff/billing/${c!.id}` };
  });
}
export async function decideClaim(_: Result, fd: FormData) {
  return staffAction("process_payments", fd, async (db, f) => {
    await db.one("SELECT decide_claim($1, $2, $3, $4)", [f.id("claim"), f.num("paid", "Amount paid", 0, 10000000), f.opt("code", 50), f.opt("reason", 255)]);
    return "Insurer's answer recorded";
  });
}
export async function appealClaim(_: Result, fd: FormData) {
  return staffAction("submit_claims", fd, async (db, f) => {
    const id = f.id("claim");
    if (!(await db.one("UPDATE claims SET claim_status = 'Appealed' WHERE claim_id = $1 AND claim_status = 'Denied' RETURNING 1", [id]))) throw new Problem("Only a denied claim can be appealed");
    await db.q("INSERT INTO claim_appeals (claim_id, appeal_level, filed_on, reason, outcome) SELECT $1, count(*) + 1, current_date, $2, 'Pending' FROM claim_appeals WHERE claim_id = $1", [id, f.text("reason", "Reason", 500)]);
    return "Appeal sent";
  });
}
export async function takePayment(_: Result, fd: FormData) {
  return staffAction("process_payments", fd, async (db, f) => {
    const claim = f.id("claim");
    const c = await db.one("SELECT patient_id FROM v_claim_balance WHERE claim_id = $1", [claim]);
    if (!c) throw new Problem("No bill with this number");
    await db.one("SELECT pay_bill($1, $2, $3, $4)", [claim, c.patient_id, f.num("amount", "Amount", 0.01, 1000000), f.pick("method", ["Cash", "Check", "Credit Card", "Debit Card"] as const, "Paid with")]);
    return "Payment recorded (pretend, no money moved)";
  });
}
export async function decideApproval(_: Result, fd: FormData) {
  return staffAction("manage_prior_authorizations", fd, async (db, f) => {
    const id = f.id("id"), to = f.pick("to", ["Approved", "Denied"] as const, "Answer");
    const r = to === "Approved"
      ? await db.one("UPDATE prior_authorizations SET status = 'Approved', authorization_number = $2, valid_from = current_date, valid_to = current_date + 90 WHERE authorization_id = $1 AND status = 'Pending' RETURNING 1", [id, f.text("detail", "Approval number", 50)])
      : await db.one("UPDATE prior_authorizations SET status = 'Denied', denial_reason = $2 WHERE authorization_id = $1 AND status = 'Pending' RETURNING 1", [id, f.text("detail", "Reason", 255)]);
    if (!r) throw new Problem("This request already has an answer");
    return "Answer recorded";
  });
}

// ---------- people and pay ----------
export async function decideTimesheet(_: Result, fd: FormData) {
  return staffAction("approve_timesheets", fd, async (db, f, me) => {
    const r = await db.one("UPDATE timesheets SET approval_status = $2, approved_by_employee_id = $3, approved_by_user_id = $4, approved_at = localtimestamp WHERE timesheet_id = $1 AND approval_status = 'Pending' AND employee_id <> $3 RETURNING 1",
      [f.id("id"), f.pick("to", ["Approved", "Rejected"] as const), me.employeeId, me.userId]);
    if (!r) throw new Problem("You can't decide this timesheet");
    return "Timesheet updated";
  });
}
export async function addShift(_: Result, fd: FormData) {
  return staffAction("manage_schedules", fd, async (db, f) => {
    const who = f.id("employee", "Employee"), date = f.date("date", "Day");
    if (await db.one("SELECT 1 FROM staff_schedule WHERE employee_id = $1 AND shift_date = $2 AND status = 'Scheduled'", [who, date])) throw new Problem("This person already has a shift that day");
    await db.q("INSERT INTO staff_schedule (employee_id, department_id, shift_id, shift_date, status) VALUES ($1, $2, $3, $4, 'Scheduled')", [who, f.id("department", "Department"), f.id("shift", "Shift"), date]);
    return "Shift added";
  });
}
export async function cancelShift(_: Result, fd: FormData) {
  return staffAction("manage_schedules", fd, async (db, f) => {
    await db.q("UPDATE staff_schedule SET status = 'Cancelled', updated_at = localtimestamp WHERE schedule_id = $1 AND status = 'Scheduled'", [f.id("id")]);
    return "Shift removed";
  });
}
export async function editEmployee(_: Result, fd: FormData) {
  return staffAction("manage_employees", fd, async (db, f, me) => {
    const id = f.id("id"), status = f.pick("status", ["Active", "Inactive"] as const, "Status");
    if (id === me.employeeId && status === "Inactive") throw new Problem("You can't deactivate yourself");
    if (status === "Inactive" && isDemoAccount((await db.one("SELECT username FROM users WHERE employee_id = $1", [id]))?.username ?? "")) throw new Problem(PROTECTED);
    await db.q("UPDATE employees SET department_id = $2, position_id = $3, status = $4, updated_at = localtimestamp WHERE employee_id = $1", [id, f.id("department", "Department"), f.id("position", "Job"), status]);
    return "Employee saved";
  });
}
export async function runPayroll(_: Result, fd: FormData) {
  return staffAction("process_payroll", fd, async (db, f) => {
    const from = f.date("from", "From"), to = f.date("to", "To");
    await db.one("SELECT generate_payroll($1, $2, $3, $4)", [`PR-${from.replaceAll("-", "")}-${Date.now().toString(36).toUpperCase()}`, from, to, f.pick("type", ["Weekly", "Biweekly", "Monthly"] as const, "How often")]);
    return "Payroll draft created";
  });
}
export async function movePayroll(_: Result, fd: FormData) {
  return staffAction("process_payroll", fd, async (db, f) => {
    const to = f.pick("to", ["Processed", "Paid", "Void"] as const);
    const from = { Processed: ["Draft"], Paid: ["Processed"], Void: ["Draft", "Processed"] }[to];
    if (!(await db.one("UPDATE payroll SET status = $2, updated_at = localtimestamp WHERE payroll_id = $1 AND status = ANY ($3) RETURNING 1", [f.id("id"), to, from]))) throw new Problem("This payroll run has already moved on");
    return to === "Paid" ? "Marked as paid (pretend, no money moved)" : to === "Processed" ? "Payroll approved" : "Payroll cancelled";
  });
}

// ---------- safety, accounts, research ----------
export async function reportSafety(_: Result, fd: FormData) {
  return staffAction("report_safety_events", fd, async (db, f, me) => {
    const at = f.date("at", "When");
    const ok = await db.one("SELECT $1::timestamp <= localtimestamp + interval '5 minutes' AS ok", [at]);
    if (!ok!.ok) throw new Problem("The time is in the future");
    await db.q("INSERT INTO safety_events (facility_id, event_type, harm_level, description, occurred_at, reported_by_employee_id, status) VALUES ($1, $2, $3, $4, $5, $6, 'Reported')",
      [f.id("facility", "Where"), f.pick("type", ["Fall", "Medication error", "Infection", "Wrong site", "Equipment failure", "Pressure injury", "Near miss", "Other"] as const, "What kind"), f.pick("harm", ["None", "Mild", "Moderate", "Severe", "Death"] as const, "Harm"), f.text("description", "What happened"), at, f.has("anonymous") ? null : me.employeeId]);
    return "Thank you. Your report was sent";
  });
}
export async function reviewSafety(_: Result, fd: FormData) {
  return staffAction("review_safety_events", fd, async (db, f) => {
    const to = f.pick("to", ["Under Review", "Closed"] as const, "Status");
    await db.q("UPDATE safety_events SET status = $2, corrective_action = coalesce($3, corrective_action) WHERE safety_event_id = $1", [f.id("id"), to, to === "Closed" ? f.text("action", "What was changed") : f.opt("action")]);
    return "Report updated";
  });
}
export async function setAccount(_: Result, fd: FormData) {
  return staffAction("edit_users", fd, async (db, f, me) => {
    const id = f.id("id"), to = f.pick("to", ["Active", "Locked"] as const);
    if (id === me.userId) throw new Problem("You can't lock your own account");
    if (isDemoAccount((await db.one("SELECT username FROM users WHERE user_id = $1", [id]))?.username ?? "")) throw new Problem(PROTECTED);
    await db.q("UPDATE users SET account_status = $2 WHERE user_id = $1", [id, to]);
    if (to === "Locked") await db.q("DELETE FROM app_sessions WHERE user_id = $1", [id]);
    return to === "Locked" ? "Account locked and signed out" : "Account unlocked";
  });
}
export async function setRole(_: Result, fd: FormData) {
  return staffAction("assign_roles", fd, async (db, f, me) => {
    const id = f.id("id"), role = f.id("role", "Role");
    if (id === me.userId) throw new Problem("You can't change your own role");
    if (isDemoAccount((await db.one("SELECT username FROM users WHERE user_id = $1", [id]))?.username ?? "")) throw new Problem(PROTECTED);
    const r = await db.one("SELECT role_name FROM roles WHERE role_id = $1 AND role_name <> 'Patient'", [role]);
    if (!r) throw new Problem("Choose a staff role");
    if (r.role_name === "Super Admin" && !me.role.includes("Super Admin")) throw new Problem("Only a super admin can give this role");
    if (!me.role.includes("Super Admin") && (await db.one("SELECT 1 FROM user_roles JOIN roles USING (role_id) WHERE user_id = $1 AND role_name = 'Super Admin'", [id]))) throw new Problem("Only a super admin can change this person");
    await db.q("DELETE FROM user_roles WHERE user_id = $1", [id]);
    await db.q("INSERT INTO user_roles (user_id, role_id) VALUES ($1, $2)", [id, role]);
    return `Role changed to ${r.role_name}`;
  });
}
export async function enroll(_: Result, fd: FormData) {
  return staffAction("manage_research", fd, async (db, f) => {
    const study = f.id("study"), patient = f.id("patient", "Patient");
    if (!f.has("consent")) throw new Problem("The patient must agree in writing first");
    if (await db.one("SELECT 1 FROM study_enrollments WHERE study_id = $1 AND patient_id = $2", [study, patient])) throw new Problem("This person is or was already in the study");
    const c = await db.one("INSERT INTO patient_consents (patient_id, consent_type, consented_by, consented_at, notes) SELECT patient_id, 'Research', concat(first_name, ' ', last_name), localtimestamp, $2 FROM patients WHERE patient_id = $1 RETURNING consent_id", [patient, `Study ${study}`]);
    await db.q("INSERT INTO study_enrollments (study_id, patient_id, consent_id, subject_code, study_arm, enrolled_on, status) SELECT $1::int, $2::int, $3::int, 'S' || $1::int::text || '-' || lpad((count(*) + 1)::text, 3, '0'), $4, current_date, 'Enrolled' FROM study_enrollments WHERE study_id = $1::int", [study, patient, c!.consent_id, f.opt("arm", 100)]);
    return "Patient enrolled";
  });
}
export async function withdraw(_: Result, fd: FormData) {
  return staffAction("manage_research", fd, async (db, f) => {
    await db.q("UPDATE study_enrollments SET status = 'Withdrawn', ended_on = greatest(current_date, enrolled_on), withdrawal_reason = $2 WHERE enrollment_id = $1 AND status = 'Enrolled'", [f.id("id"), f.text("reason", "Reason", 255)]);
    return "Patient withdrawn from the study";
  });
}
