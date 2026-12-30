import "server-only";
import type { LucideIcon } from "lucide-react";
import { Activity, Ambulance, Baby, Bone, Brain, Dumbbell, HandHeart, HeartPulse, Hospital, Ribbon, Salad, Scan, Scissors, Smile, Sun, Wind } from "lucide-react";
import { q, type Row } from "./db";
import type { T } from "./i18n";

export type Department = { name: string; icon: LucideIcon; about: string; helps: string };
/** What the public site says about each department. `name` matches the database. The text is translated in src/i18n. */
export const DEPARTMENTS: Department[] = [
  { name: "Emergency", icon: Ambulance, about: "Open day and night for sudden illness and injuries.", helps: "Chest pain, bad cuts, trouble breathing" },
  { name: "Cardiology", icon: HeartPulse, about: "Heart and blood vessel care, from check-ups to stents.", helps: "High blood pressure, irregular heartbeat, heart failure" },
  { name: "Neurology", icon: Brain, about: "Care for the brain, spine and nerves.", helps: "Headaches, seizures, stroke recovery" },
  { name: "Oncology", icon: Ribbon, about: "Cancer care with one team from the first test to follow-up.", helps: "Chemotherapy, second opinions, support for families" },
  { name: "Orthopedics", icon: Bone, about: "Bones, joints and muscles, with and without surgery.", helps: "Knee and hip pain, broken bones, sports injuries" },
  { name: "Pediatrics", icon: Baby, about: "Care for babies, children and teens.", helps: "Check-ups, vaccines, asthma" },
  { name: "Intensive Care", icon: Activity, about: "Round-the-clock care for very ill patients, and follow-up visits after a hospital stay.", helps: "Recovery visits, diabetes, long-term conditions" },
  { name: "General Surgery", icon: Scissors, about: "Planned and urgent operations, many through small cuts.", helps: "Hernia, gallbladder, appendix" },
  { name: "Dermatology", icon: Sun, about: "Skin, hair and nail care.", helps: "Rashes, acne, mole checks" },
  { name: "Gastroenterology", icon: Salad, about: "Care for the stomach, bowel and liver.", helps: "Heartburn, stomach pain, bowel screening" },
  { name: "Pulmonology", icon: Wind, about: "Help with breathing and lung conditions.", helps: "Asthma, long-lasting cough, sleep apnea" },
  { name: "Behavioral Health", icon: Smile, about: "Mental health care in a private setting.", helps: "Anxiety, low mood, stress" },
  { name: "Physical Therapy", icon: Dumbbell, about: "Exercises and hands-on treatment to help you move again.", helps: "Back pain, recovery after surgery, balance" },
  { name: "Radiology", icon: Scan, about: "X-rays, ultrasound, CT and MRI scans, read by our own team.", helps: "X-ray, MRI, mammogram" },
  { name: "Social Services", icon: HandHeart, about: "Practical help with housing, transport, food and care at home.", helps: "Rides to visits, home care, paperwork" },
  { name: "Inpatient Services", icon: Hospital, about: "Everything about a stay in the hospital, from arrival to going home.", helps: "Admission, visiting, going home" },
];
export const slug = (name: string) => name.toLowerCase().replaceAll(" ", "-");

/** Doctors anyone can book. Pathologists and radiologists don't see patients directly. */
export async function publicDoctors(): Promise<Row[]> {
  return q(`SELECT v.provider_id, v.provider_name, v.specialty, d.department_name, p.languages, extract(year FROM e.hire_date)::int AS since,
              CASE WHEN pos.position_name LIKE 'Nurse Practitioner%' THEN 'Nurse practitioner' WHEN pos.position_name LIKE 'Physician Assistant%' THEN 'Physician assistant' ELSE 'Doctor' END AS title
            FROM v_provider v JOIN providers p USING (provider_id) JOIN departments d USING (department_id) JOIN employees e ON e.employee_id = v.employee_id LEFT JOIN positions pos USING (position_id)
            WHERE v.is_active AND p.deleted_at IS NULL AND e.status = 'Active' AND v.specialty NOT IN ('Pathology', 'Radiology') ORDER BY v.provider_name`);
}

const plain = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
/** Finds words in the name, the specialty, the department and what the department helps with, in the visitor's language or in English. */
export function matches(find: string, t: T, ...texts: string[]) {
  const all = plain(texts.flatMap((x) => [x, t(x)]).join(" "));
  return plain(find).split(/\s+/).every((w) => all.includes(w));
}
