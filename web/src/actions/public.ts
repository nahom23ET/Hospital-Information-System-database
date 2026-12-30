"use server";
import { publicAction, Problem, type Result } from "@/lib/action";
import { getT } from "@/lib/i18n";
import { today } from "@/lib/format";

/** Anyone can send this, so it is small, capped, and never touches a patient record. The front desk answers it. */
export async function requestVisit(_: Result, fd: FormData) {
  const { t, lang } = await getT();
  return publicAction(fd, async (db, f) => {
    if (f.opt("website")) return { go: "/request?sent=0" }; // only a robot fills in the hidden field
    const dob = f.date("dob", t("Date of birth"));
    if (dob > today() || dob < "1900-01-01") throw new Problem(t("Enter a valid date of birth."));
    const phone = f.text("phone", t("Phone"), 50);
    if (phone.replace(/\D/g, "").length < 7) throw new Problem(t("Enter a phone number with at least 7 digits."));
    const provider = f.optId("provider"), department = f.optId("department");
    const doc = provider ? await db.one("SELECT department_id FROM v_provider WHERE provider_id = $1 AND is_active", [provider]) : undefined;
    if (provider && !doc) throw new Problem(t("Choose a doctor from the list."));
    const waiting = await db.one("SELECT count(*) AS n FROM appointment_requests WHERE status = 'New'");
    if (waiting!.n >= 200) throw new Problem(t("We have too many requests right now. Try again tomorrow."));
    const r = await db.one(
      `INSERT INTO appointment_requests (full_name, dob, phone, preferred_language, department_id, provider_id, reason, best_time, visit_kind) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING request_id`,
      [f.text("name", t("Full name"), 150), dob.slice(0, 10), phone, { en: "English", es: "Spanish", fr: "French" }[lang], doc?.department_id ?? department, provider, f.text("reason", t("What do you need help with?"), 500),
        f.pick("time", ["Any", "Morning", "Afternoon"] as const, t("Best time")), f.pick("kind", ["In person", "Video"] as const, t("Type of visit"))]);
    return { go: `/request?sent=${r!.request_id}` };
  });
}
