import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { dayTime } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { Card, PageHead, Table, Tabs } from "@/components/ui";

export const metadata = { title: "Audit log" };
export default async function Audit({ searchParams }: { searchParams: Search }) {
  const me = await staff("view_audit_logs");
  const { t } = await getT();
  const charts = me.perms.has("view_chart_access_logs"), view = charts && (await searchParams).view === "charts" ? "charts" : "changes";
  const rows = view === "charts"
    ? await q("SELECT l.*, u.username, p.first_name, p.last_name, p.mrn FROM chart_access_logs l LEFT JOIN users u USING (user_id) JOIN patients p ON p.patient_id = l.patient_id ORDER BY accessed_at DESC LIMIT 200")
    : await q("SELECT a.*, u.username FROM audit_logs a LEFT JOIN users u ON u.user_id = a.actor_user_id ORDER BY audit_id DESC LIMIT 200");
  return <><PageHead title={t("Audit log")} sub="The latest 200 entries. Nobody can change or delete them." />
    {charts && <Tabs label="Audit log" current={view} items={[{ key: "changes", label: "Changes", href: "?" }, { key: "charts", label: "Who opened a chart", href: "?view=charts" }]} />}
    <Card flush>{view === "charts" ? <Table caption="Chart access" head={["When", "Who", "Patient", "Section"]} rows={rows.map((r) => [dayTime(r.accessed_at), r.username, `${r.first_name} ${r.last_name}, ${r.mrn}`, r.section_viewed])} />
      : <Table caption="Changes" head={["When", "Who", "What", "Record", "Fields"]} empty="Nothing has changed since the last reset." rows={rows.map((r) => [dayTime(r.event_time), r.username ?? "Patient or system", r.action_type, `${r.entity_name} ${r.entity_pk}`, r.changed_columns])} />}</Card></>;
}
