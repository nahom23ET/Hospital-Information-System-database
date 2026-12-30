// One ready-made account for each kind of job. Everyone uses the same demo password.
export const ACCOUNTS: [string, string, string][] = [
  ["Patient", "william.jackson", "William Jackson"], ["Doctor", "james.wilson", "James Wilson"], ["Surgeon", "william.lewis", "William Lewis"], ["Nurse", "ava.rodriguez", "Ava Rodriguez"],
  ["Front desk", "brianna.morris", "Brianna Morris"], ["Pharmacist", "brooklyn.torres", "Brooklyn Torres"], ["Lab technician", "aria.reed", "Aria Reed"], ["Imaging technician", "riley.rivera", "Riley Rivera"],
  ["Billing", "aaron.ramirez", "Aaron Ramirez"], ["Human resources", "vanessa.coleman", "Vanessa Coleman"], ["Payroll", "stella.james", "Stella James"], ["Hospital manager", "marcus.bryant", "Marcus Bryant"],
  ["System administrator", "mason.jordan", "Mason Jordan"],
];
export const MORE: [string, string][] = [
  ["Nurse practitioner", "amelia.green"], ["Physician assistant", "logan.carter"], ["Medical assistant", "scarlett.roberts"], ["Care technician", "chloe.parker"], ["Therapist", "joseph.sanchez"], ["Phlebotomist", "nora.morgan"],
  ["Patient access", "madison.flores"], ["Insurance coordinator", "hazel.brooks"], ["Claims processor", "christopher.kelly"], ["Medical coder", "andrew.watson"], ["Medical records", "jonathan.butler"], ["HR staff", "chloe.sullivan"],
  ["Department manager", "violet.sanders"], ["Compliance officer", "nathan.wallace"], ["Auditor", "claire.washington"], ["Research staff", "aria.woods"], ["IT support", "jordan.simmons"], ["Database administrator", "katherine.fisher"],
  ["Housekeeping", "monica.hughes"], ["Transport", "cole.jenkins"], ["Security", "darnell.price"],
];

/** Anyone can sign in as an administrator here, so nobody may lock the shared demo sign-ins for the next visitor. */
export const isDemoAccount = (username: string) => ACCOUNTS.some(([, u]) => u === username) || MORE.some(([, u]) => u === username);
