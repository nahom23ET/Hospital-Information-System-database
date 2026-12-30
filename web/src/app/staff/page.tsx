import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { longDay, time, today } from "@/lib/format";
import { worklist } from "@/lib/assistant";
import { Refresh } from "@/components/video-client";
import { Card, Note, PageHead, Stack, Stat, Status, Table } from "@/components/ui";

export default async function StaffHome({ searchParams }: { searchParams: Promise<{ denied?: string }> }) {
  const me = await staff();
  const { t, lang } = await getT();
  const { denied } = await searchParams;
  const [work, day, shifts] = await Promise.all([
    worklist(me),
    me.providerId ? q("SELECT a.*, (SELECT state FROM v_video x WHERE x.appointment_id = a.appointment_id) AS video, p.first_name, p.last_name, p.mrn, EXISTS (SELECT 1 FROM check_ins c WHERE c.appointment_id = a.appointment_id) AS checked_in FROM appointments a JOIN patients p USING (patient_id) WHERE provider_id = $1 AND appt_datetime::date = current_date AND a.status <> 'Cancelled' ORDER BY appt_datetime", [me.providerId]) : [],
    q("SELECT ss.shift_date, s.shift_name, s.start_time, s.end_time, d.department_name FROM staff_schedule ss JOIN shifts s USING (shift_id) JOIN departments d USING (department_id) WHERE employee_id = $1 AND shift_date >= current_date AND ss.status = 'Scheduled' ORDER BY 1 LIMIT 3", [me.employeeId]),
  ]);
  const open = work.filter((w) => w.count), clear = work.filter((w) => !w.count);
  return (
    <>
      <PageHead title={t("Hello, {name}", { name: me.name.split(" ")[0] })} sub={`${longDay(today(), lang)}. ${me.position}`} />
      <Stack>
        {(me.perms.has("record_vitals") || me.perms.has("edit_appointments")) && <Refresh every={20} again={t("Check again")} />}
        {denied && <Note tone="warn">{t("Your role can't open that page.")}</Note>}
        {open.length > 0 && <section aria-labelledby="work"><h2 id="work" className="mb-3 text-lg font-bold">{t("Waiting for you")}</h2><div className="grid grid-cols-2 gap-3 sm:gap-4 lg:grid-cols-3">{open.map((w) => <Stat key={w.label} label={t(w.label)} value={w.count} href={w.href} tone={w.tone} />)}</div></section>}
        {clear.length > 0 && <p className="text-muted">{t("All clear")}: {clear.map((w) => t(w.label).toLowerCase()).join(", ")}.</p>}
        {!work.length && <Note>{t("Your role has no open tasks here. You can see your shifts and report a safety problem.")}</Note>}
        {me.providerId && <Card title={t("My patients today")} flush><Table caption="My patients today" head={["Time", "Patient", "Status", ""]} empty="No appointments today." rows={day.map((a) => [time(a.appt_datetime), <><strong>{a.first_name} {a.last_name}</strong> <span className="text-muted">{a.mrn}</span></>, ["Ready", "Waiting", "Live"].includes(a.video) ? <Link key="s" className="link" href={`/staff/video/${a.appointment_id}`}>{a.video === "Waiting" ? "Waiting by video" : "Video room"}</Link> : <Status key="s" value={a.checked_in ? "Checked in" : a.status} />, <Link key="l" className="link" href={`/staff/patients/${a.patient_id}`}>Open chart<span className="sr-only"> of {a.first_name} {a.last_name}</span></Link>])} /></Card>}
        <Card title={t("My next shifts")} flush><Table caption="My next shifts" head={["Day", "Shift", "Department"]} empty={t("You have no shifts coming up.")} rows={shifts.map((s) => [longDay(s.shift_date), `${s.shift_name}, ${s.start_time.slice(0, 5)} to ${s.end_time.slice(0, 5)}`, s.department_name])} /></Card>
      </Stack>
    </>
  );
}
