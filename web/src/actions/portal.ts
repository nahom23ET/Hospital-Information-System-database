"use server";
import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { patientAction, Problem, type Result } from "@/lib/action";
import { getSession, viewRecord, type Patient } from "@/lib/auth";
import { getT } from "@/lib/i18n";

/** Care teams need to know when a caregiver wrote, not the patient. */
const writer = (me: Patient) => me.caring && `${me.own.name} (${me.caring.relationship})`;

export async function switchRecord(fd: FormData) {
  const me = await getSession();
  if (me?.kind !== "patient") redirect("/login");
  await viewRecord(me, Number(fd.get("patient")));
  revalidatePath("/", "layout");
  redirect("/portal");
}

export async function endAccess(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    if (me.caring) throw new Problem(t("Only the patient can do this."));
    const r = await db.one("UPDATE patient_proxies SET ended_at = localtimestamp WHERE proxy_id = $1 AND patient_id = $2 AND ended_at IS NULL RETURNING 1", [f.id("id"), me.patientId]);
    if (!r) throw new Problem(t("This person no longer has access."));
    return t("Access stopped.");
  });
}

export async function bookVisit(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const video = f.opt("kind") === "Video";
    const a = await db.one("SELECT book_appointment($1, $2, $3, 30) AS id", [me.patientId, f.id("provider", t("Doctor")), f.date("at", t("Time"))]);
    if (video) await db.q("INSERT INTO telehealth_sessions (appointment_id, platform, patient_state, outcome) VALUES ($1, 'Video visit', 'IN', 'Scheduled')", [a!.id]);
    return { go: video ? `/portal/video/${a!.id}` : "/portal/appointments?booked=1" };
  });
}

export async function cancelVisit(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const r = await db.one(
      `UPDATE appointments SET status = 'Cancelled', cancelled_at = localtimestamp, cancel_reason = 'Cancelled by the patient online'
       WHERE appointment_id = $1 AND patient_id = $2 AND status = 'Scheduled' AND appt_datetime > localtimestamp RETURNING 1`, [f.id("id"), me.patientId]);
    if (!r) throw new Problem(t("This appointment can no longer be cancelled online."));
    return t("Your appointment is cancelled.");
  });
}

export async function checkInOnline(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const r = await db.one(
      `INSERT INTO check_ins (patient_id, appointment_id, method, status, symptoms)
       SELECT patient_id, appointment_id, 'Mobile', 'Waiting', $3 FROM appointments a
       WHERE appointment_id = $1 AND patient_id = $2 AND status = 'Scheduled' AND appt_datetime::date = current_date
         AND NOT EXISTS (SELECT 1 FROM check_ins c WHERE c.appointment_id = a.appointment_id) RETURNING 1`, [f.id("id"), me.patientId, f.opt("symptoms", 1000)]);
    if (!r) throw new Problem(t("You can only check in once, on the day of your visit."));
    return t("You are checked in.");
  });
}

export async function sendMessage(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const provider = f.id("provider", t("Doctor"));
    if (!(await db.one("SELECT 1 FROM providers WHERE provider_id = $1 AND is_active", [provider]))) throw new Problem(t("Choose a doctor from the list."));
    await db.q("INSERT INTO patient_messages (patient_id, provider_id, sent_by, subject, body, sent_at, written_by) VALUES ($1, $2, 'Patient', $3, $4, localtimestamp, $5)",
      [me.patientId, provider, f.opt("subject", 150), f.text("body", t("Message"), 3000), writer(me)]);
    return t("Your message was sent.");
  });
}

export async function askRefill(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const p = await db.one("SELECT p.provider_id, m.med_name, m.strength FROM prescriptions p JOIN medications m USING (medication_id) WHERE prescription_id = $1 AND patient_id = $2 AND status = 'Active'", [f.id("id"), me.patientId]);
    if (!p) throw new Problem(t("This prescription is not active."));
    const subject = `Refill request: ${p.med_name} ${p.strength ?? ""}`.trim();
    if (await db.one("SELECT 1 FROM patient_messages WHERE patient_id = $1 AND subject = $2 AND sent_at > localtimestamp - interval '1 day'", [me.patientId, subject])) throw new Problem(t("You already asked for this refill today."));
    await db.q("INSERT INTO patient_messages (patient_id, provider_id, sent_by, subject, body, sent_at, written_by) VALUES ($1, $2, 'Patient', $3, 'Please refill this prescription.', localtimestamp, $4)", [me.patientId, p.provider_id, subject, writer(me)]);
    return t("Your refill request was sent to your doctor.");
  });
}

export async function payBill(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const claim = f.id("claim");
    await db.one("SELECT pay_bill($1, $2, $3, $4)", [claim, me.patientId, f.num("amount", t("Amount"), 0.01, 1000000), f.pick("method", ["Credit Card", "Debit Card", "ACH"] as const, t("Pay with"))]);
    return t("Payment recorded. This was a pretend payment: no money moved.");
  });
}

export async function startPlan(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    await db.one("SELECT start_payment_plan($1, $2, $3)", [f.id("claim"), me.patientId, Number(f.pick("months", ["3", "6", "12"] as const, t("How many months")))]);
    return t("Your payment plan has started.");
  });
}

export async function stopPlan(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const r = await db.one("UPDATE payment_plans SET stopped_at = localtimestamp WHERE claim_id = $1 AND patient_id = $2 AND stopped_at IS NULL RETURNING 1", [f.id("claim"), me.patientId]);
    if (!r) throw new Problem(t("This plan has already stopped."));
    return t("Your payment plan has stopped. The rest of the bill is due now.");
  });
}

// ---------- video visits ----------
/** The steps of a video visit. "demo" lets one visitor see the whole visit without a second person signed in as the doctor. */
export async function moveVideo(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const id = f.id("id"), step = f.pick("step", ["join", "leave", "demo", "end"] as const);
    const v = await db.one("SELECT state FROM v_video WHERE appointment_id = $1 AND patient_id = $2", [id, me.patientId]);
    if (!v) throw new Problem(t("This is not a video visit."));
    if (step === "join" && v.state === "Ready") await db.q("UPDATE telehealth_sessions SET joined_at = localtimestamp WHERE appointment_id = $1", [id]);
    if (step === "leave" && v.state === "Waiting") await db.q("UPDATE telehealth_sessions SET joined_at = NULL WHERE appointment_id = $1", [id]);
    if (step === "demo") await db.one("SELECT start_video($1)", [id]);
    if (step === "end" && v.state === "Live") await db.q("UPDATE telehealth_sessions SET ended_at = localtimestamp, outcome = 'Completed' WHERE appointment_id = $1", [id]);
    return { join: t("You are in the waiting room."), leave: t("You left the waiting room."), demo: t("Your doctor is here."), end: t("The visit has ended.") }[step];
  });
}

export async function saveContact(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    const lang = f.pick("language", ["English", "Spanish", "French"] as const, t("Preferred language"));
    await db.q("UPDATE patients SET preferred_name = $2, pronouns = $3, phone = $4, preferred_language = $5, updated_at = localtimestamp WHERE patient_id = $1",
      [me.patientId, f.opt("preferred", 100), f.opt("pronouns", 50), f.text("phone", t("Phone"), 50), lang]);
    const line1 = f.opt("line1", 150);
    if (line1) {
      const v = [me.patientId, line1, f.opt("line2", 150), f.text("city", t("City"), 100), f.text("state", t("State"), 50), f.text("postal", t("ZIP code"), 20)];
      const row = await db.one("SELECT patient_address_id id FROM patient_addresses WHERE patient_id = $1 ORDER BY is_primary DESC NULLS LAST, 1 LIMIT 1", [me.patientId]);
      if (row) await db.q("UPDATE patient_addresses SET line1 = $2, line2 = $3, city = $4, state = $5, postal_code = $6, updated_at = localtimestamp WHERE patient_id = $1 AND patient_address_id = $7", [...v, row.id]);
      else await db.q("INSERT INTO patient_addresses (patient_id, line1, line2, city, state, postal_code, country, is_primary, is_active) VALUES ($1, $2, $3, $4, $5, $6, 'USA', true, true)", v);
    }
    // A caregiver keeps their own language.
    if (!me.caring) (await cookies()).set("lang", { English: "en", Spanish: "es", French: "fr" }[lang], { path: "/", maxAge: 31536000, sameSite: "lax" });
    return t("Your details are saved.");
  });
}

export async function saveEmergency(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    await db.q("INSERT INTO patient_emergency_contacts (patient_id, contact_name, relationship_to_patient, phone, is_primary) VALUES ($1, $2, $3, $4, NOT EXISTS (SELECT 1 FROM patient_emergency_contacts WHERE patient_id = $1))",
      [me.patientId, f.text("name", t("Name"), 150), f.opt("relationship", 50), f.text("phone", t("Phone"), 50)]);
    return t("Contact added.");
  });
}

export async function removeEmergency(_: Result, fd: FormData) {
  const { t } = await getT();
  return patientAction(fd, async (db, f, me) => {
    await db.q("DELETE FROM patient_emergency_contacts WHERE contact_id = $1 AND patient_id = $2", [f.id("id"), me.patientId]);
    return t("Contact removed.");
  });
}
