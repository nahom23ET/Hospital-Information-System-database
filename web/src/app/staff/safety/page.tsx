import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import { reportSafety, reviewSafety } from "@/actions/hospital";
import { ActionForm, FormDialog } from "@/components/client";
import { Area, Card, Hidden, Input, PageHead, Pair, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Safety reports" };
export default async function Safety() {
  const me = await staff("report_safety_events");
  const { t } = await getT();
  const review = me.perms.has("review_safety_events");
  const [places, now, rows] = await Promise.all([
    q("SELECT facility_id AS value, facility_name AS label FROM facilities WHERE is_active ORDER BY 1"), one("SELECT to_char(localtimestamp, 'YYYY-MM-DD\"T\"HH24:MI') AS at"),
    q("SELECT s.*, f.facility_name, e.first_name || ' ' || e.last_name AS by FROM safety_events s LEFT JOIN facilities f USING (facility_id) LEFT JOIN employees e ON e.employee_id = s.reported_by_employee_id WHERE $1 OR s.reported_by_employee_id = $2 ORDER BY (s.status = 'Closed'), occurred_at DESC", [review, me.employeeId]),
  ]);
  return (
    <><PageHead title={t("Safety reports")} sub="Report anything that harmed or could have harmed someone." />
      <Stack>
        <div className="max-w-2xl"><Card title="Report a problem"><ActionForm action={reportSafety} submit="Send report" busy="Sending…"><Pair><Select label="What kind" name="type" required placeholder="Choose" options={["Fall", "Medication error", "Infection", "Wrong site", "Equipment failure", "Pressure injury", "Near miss", "Other"]} /><Select label="Harm" name="harm" required defaultValue="None" options={["None", "Mild", "Moderate", "Severe", "Death"]} /></Pair><Pair><Select label="Where" name="facility" required defaultValue={places[0]?.value as number} options={places as never} /><Input label="When" name="at" type="datetime-local" required defaultValue={now!.at} max={now!.at} /></Pair><Area label="What happened" name="description" required hint="Leave out names. Say what happened and what helped." /><label className="flex min-h-11 items-center gap-2 font-semibold"><input type="checkbox" name="anonymous" className="size-5" />Send without my name</label></ActionForm></Card></div>
        <Card title={review ? "All reports" : "My reports"} flush><Table caption="Safety reports" head={["When", "What", "Harm", "Status", review ? "" : "What changed"]} empty="No reports." rows={rows.map((s) => [dayTime(s.occurred_at), <><strong>{s.event_type}</strong>, {s.facility_name}<span className="block max-w-prose">{s.description}</span>{review && <span className="block text-sm text-muted">{s.by ? `Sent by ${s.by}` : "Sent without a name"}</span>}{review && s.corrective_action && <span className="block text-sm"><strong>Changed:</strong> {s.corrective_action}</span>}</>, <Status key="h" value={s.harm_level} />, <Status key="s" value={s.status} />,
          review ? s.status !== "Closed" && <FormDialog key="f" small open="Review" title="Review this report" action={reviewSafety} submit="Save"><Hidden name="id" value={s.safety_event_id} /><p>{s.description}</p><Select label="Status" name="to" required defaultValue="Under Review" options={["Under Review", "Closed"]} /><Area label="What was changed so it won't happen again" name="action" defaultValue={s.corrective_action ?? ""} hint="Needed to close the report." /></FormDialog> : s.corrective_action])} /></Card>
      </Stack></>
  );
}
