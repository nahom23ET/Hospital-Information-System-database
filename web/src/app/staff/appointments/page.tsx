import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { addDays, isDate, longDay, time, today } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { doctors, type Search } from "@/lib/options";
import { cancelFor, checkIn, startVisit } from "@/actions/hospital";
import { ActionForm, AutoSubmit, FormDialog } from "@/components/client";
import { Area, Badge, Card, Hidden, Input, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Appointments" };
export default async function Appointments({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_appointments");
  const { t } = await getT();
  const sp = await searchParams;
  const date = isDate(sp.date) ? sp.date : today();
  const provider = /^\d{1,9}$/.test(sp.provider ?? "") ? sp.provider! : sp.provider === undefined && me.providerId ? String(me.providerId) : "";
  const can = (p: string) => me.perms.has(p);
  const [rows, docs, rooms] = await Promise.all([
    q(`SELECT a.*, (SELECT state FROM v_video x WHERE x.appointment_id = a.appointment_id) AS video, p.first_name, p.last_name, p.mrn, p.phone, v.provider_name, d.department_name, c.checkin_id, c.triage_level, c.symptoms, c.checkin_time, e.encounter_id
       FROM appointments a JOIN patients p USING (patient_id) JOIN v_provider v USING (provider_id) LEFT JOIN departments d ON d.department_id = a.department_id
       LEFT JOIN LATERAL (SELECT * FROM check_ins WHERE appointment_id = a.appointment_id ORDER BY checkin_id DESC LIMIT 1) c ON true
       LEFT JOIN encounters e ON e.checkin_id = c.checkin_id AND e.deleted_at IS NULL
       WHERE appt_datetime::date = $1 AND ($2 = '' OR a.provider_id::text = $2) ORDER BY appt_datetime, a.appointment_id`, [date, provider]),
    doctors(),
    can("create_encounters") ? q("SELECT room_id AS value, 'Room ' || room_number || ', ' || department_name AS label FROM rooms JOIN departments USING (department_id) WHERE rooms.status = 'Available' AND room_type = 'Exam' ORDER BY 2") : [],
  ]);
  const link = (d: string) => `?${new URLSearchParams({ date: d, provider })}`;
  return (
    <>
      <PageHead title={t("Appointments")} sub={longDay(date)}>{can("create_appointments") && <Link className="btn btn-primary" href="/staff/appointments/new">Book an appointment</Link>}</PageHead>
      <Stack>
        <div className="flex flex-wrap items-end gap-3">
          <AutoSubmit key={`${date}${provider}`} className="flex flex-wrap items-end gap-3"><Input label="Day" name="date" type="date" required defaultValue={date} /><Select label="Doctor" name="provider" required={false} placeholder="All doctors" defaultValue={provider} options={docs} /><button className="btn btn-plain">Show</button></AutoSubmit>
          <Link className="btn btn-plain" href={link(addDays(date, -1))}>Day before</Link><Link className="btn btn-plain" href={link(today())}>Today</Link><Link className="btn btn-plain" href={link(addDays(date, 1))}>Day after</Link>
        </div>
        <Card flush><Table caption="Appointments" head={["Time", "Patient", "Doctor", "Status", ""]} empty="No appointments on this day." rows={rows.map((a) => {
          const name = `${a.first_name} ${a.last_name}`, waiting = !a.video && a.checkin_id && !a.encounter_id && a.status === "Scheduled";
          return [<strong key="t" className="num">{time(a.appt_datetime)}</strong>, <>{can("view_patients") ? <Link className="link font-semibold" href={`/staff/patients/${a.patient_id}`}>{name}</Link> : <strong>{name}</strong>}<span className="block text-sm text-muted">{a.mrn}{a.phone && `, ${a.phone}`}</span></>, <>{a.provider_name}<span className="block text-sm text-muted">{a.department_name}</span></>,
            <>{a.video && <span className="mr-1"><Badge tone={a.video === "Waiting" ? "warn" : "main"}>{a.video === "Waiting" ? "Waiting by video" : a.video === "Live" ? "On video now" : "Video"}</Badge></span>}<Status value={waiting ? "Pending" : a.status} label={waiting ? `Here since ${time(a.checkin_time)}` : a.status === "NoShow" ? "Did not come" : undefined} />{waiting && <span className="mt-1 block text-sm">{a.triage_level && `${a.triage_level} urgency. `}{a.symptoms}</span>}{a.cancel_reason && <span className="mt-1 block text-sm text-muted">{a.cancel_reason}</span>}</>,
            <div key="a" className="flex flex-wrap gap-2">
              {["Ready", "Waiting", "Live"].includes(a.video) && <Link className="btn btn-primary btn-sm" href={`/staff/video/${a.appointment_id}`}>Video room</Link>}
              {a.encounter_id && can("view_encounters") && <Link className="btn btn-plain btn-sm" href={`/staff/visits/${a.encounter_id}`}>Open visit</Link>}
              {waiting && can("create_encounters") && <FormDialog small tone="primary" open="Start visit" title={`Start the visit of ${name}`} action={startVisit} submit="Start visit"><Hidden name="checkin" value={a.checkin_id} /><Select label="Type of visit" name="type" required defaultValue="Outpatient" options={["Outpatient", "Inpatient", "ER"]} /><Select label="Room" name="room" placeholder="No room yet" options={rooms as never} /></FormDialog>}
              {a.status === "Scheduled" && !a.video && !a.checkin_id && date === today() && can("edit_appointments") && <FormDialog small tone="primary" open="Check in" title={`Check in ${name}`} action={checkIn} submit="Check in"><Hidden name="id" value={a.appointment_id} /><Select label="How urgent" name="triage" required defaultValue="Low" options={["Low", "Medium", "High"]} /><Area label="Symptoms" name="symptoms" rows={2} /></FormDialog>}
              {a.status === "Scheduled" && !a.checkin_id && can("cancel_appointments") && <>{date >= today() && <FormDialog small open="Cancel" title={`Cancel the appointment of ${name}`} action={cancelFor} submit="Cancel appointment" submitTone="bad"><Hidden name="id" value={a.appointment_id} /><Hidden name="to" value="Cancelled" /><Input label="Reason" name="reason" maxLength={255} /></FormDialog>}{date <= today() && <ActionForm inline tone="plain" action={cancelFor} submit="Did not come" confirm="Sure?"><Hidden name="id" value={a.appointment_id} /><Hidden name="to" value="NoShow" /></ActionForm>}</>}
            </div>];
        })} /></Card>
      </Stack>
    </>
  );
}
