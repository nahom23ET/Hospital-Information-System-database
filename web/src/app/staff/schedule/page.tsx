import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, dayTime, longDay } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { Card, PageHead, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "My schedule" };
export default async function Schedule() {
  const me = await staff();
  const { t, lang } = await getT();
  const [shifts, sheets] = await Promise.all([q("SELECT ss.*, s.shift_name, s.start_time, s.end_time, d.department_name, ss.shift_date >= current_date AS ahead FROM staff_schedule ss JOIN shifts s USING (shift_id) JOIN departments d ON d.department_id = ss.department_id WHERE employee_id = $1 ORDER BY shift_date", [me.employeeId]), q("SELECT * FROM timesheets WHERE employee_id = $1 ORDER BY work_date DESC LIMIT 30", [me.employeeId])]);
  const row = (s: (typeof shifts)[number]) => [longDay(s.shift_date, lang), `${s.shift_name}, ${s.start_time.slice(0, 5)} to ${s.end_time.slice(0, 5)}`, s.department_name, <Status key="s" value={s.status} />];
  return <><PageHead title={t("My schedule")} /><Stack><Card title={t("My next shifts")} flush><Table caption="Next shifts" head={["Day", "Shift", "Department", "Status"]} empty={t("You have no shifts coming up.")} rows={shifts.filter((s) => s.ahead).map(row)} /></Card><Card title="Earlier shifts" flush><Table caption="Earlier shifts" head={["Day", "Shift", "Department", "Status"]} rows={shifts.filter((s) => !s.ahead).reverse().map(row)} /></Card><Card title="My timesheets" flush><Table caption="My timesheets" head={["Day", "From", "To", "Status"]} rows={sheets.map((s) => [day(s.work_date), dayTime(s.clock_in), dayTime(s.clock_out), <Status key="s" value={s.approval_status} />])} /></Card></Stack></>;
}
