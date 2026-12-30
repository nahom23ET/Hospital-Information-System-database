import type { Metadata } from "next";
import { staff } from "@/lib/auth";
import { getPrefs, getT } from "@/lib/i18n";
import { shellLabels } from "@/lib/labels";
import { assistantLabels } from "@/lib/assistant-labels";
import { Shell, type NavItem } from "@/components/shell";
import { Assistant } from "@/components/assistant";

export const metadata: Metadata = { title: { default: "Staff", template: "%s | Staff" } };

export default async function StaffLayout({ children }: { children: React.ReactNode }) {
  const me = await staff();
  const [{ t }, prefs] = [await getT(), await getPrefs()];
  const show = (items: [string | null, NavItem][]) => items.filter(([p]) => !p || p.split("|").some((x) => me.perms.has(x))).map(([, i]) => ({ ...i, label: t(i.label) }));
  const groups = [
    { items: show([[null, { href: "/staff", label: "Home", icon: "home" }], ["view_reports", { href: "/staff/dashboard", label: "Dashboard", icon: "chart" }], ["view_patients", { href: "/staff/patients", label: "Patients", icon: "patients" }], ["view_appointments", { href: "/staff/appointments", label: "Appointments", icon: "calendar" }], ["view_appointments|record_vitals", { href: "/staff/waiting", label: "Waiting room", icon: "activity" }], ["create_appointments", { href: "/staff/requests", label: "Requests", icon: "list" }], ["send_patient_messages", { href: "/staff/messages", label: "Messages", icon: "message" }]]) },
    { title: t("Care"), items: show([["view_alerts", { href: "/staff/alerts", label: "Safety alerts", icon: "alert" }], ["sign_clinical_notes", { href: "/staff/notes", label: "Notes", icon: "doc" }], ["administer_medications", { href: "/staff/doses", label: "Give medications", icon: "meds" }], ["dispense_medications", { href: "/staff/pharmacy", label: "Pharmacy", icon: "pill" }], ["update_lab_results", { href: "/staff/labs", label: "Lab work", icon: "lab" }], ["perform_imaging|read_imaging", { href: "/staff/imaging", label: "Scans", icon: "image" }], ["view_surgery", { href: "/staff/surgery", label: "Surgery", icon: "surgery" }], ["manage_blood_bank", { href: "/staff/blood", label: "Blood bank", icon: "blood" }], ["manage_research", { href: "/staff/research", label: "Research", icon: "research" }]]) },
    { title: t("Hospital"), items: show([["view_beds", { href: "/staff/beds", label: "Bed board", icon: "bed" }], ["manage_rooms", { href: "/staff/rooms", label: "Rooms", icon: "building" }], ["manage_inventory", { href: "/staff/inventory", label: "Supplies", icon: "list" }], ["view_claims", { href: "/staff/billing", label: "Billing", icon: "billing" }], ["manage_employees|view_timesheets|view_payroll|manage_schedules", { href: "/staff/people", label: "People and pay", icon: "pay" }], [null, { href: "/staff/schedule", label: "My schedule", icon: "calendar" }], ["report_safety_events", { href: "/staff/safety", label: "Safety reports", icon: "safety" }]]) },
    { title: t("System"), items: show([["view_users", { href: "/staff/users", label: "Accounts", icon: "staff" }], ["view_audit_logs", { href: "/staff/audit", label: "Audit log", icon: "shield" }]]) },
  ].filter((g) => g.items.length);
  return <Shell brand={t("Main Hospital")} who={me.name} role={t(me.role)} groups={groups} prefs={prefs} t={shellLabels(t)} extra={<Assistant labels={assistantLabels(t, "staff")} />}>{children}</Shell>;
}
