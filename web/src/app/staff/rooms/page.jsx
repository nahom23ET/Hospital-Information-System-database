import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { setRoom } from "@/actions/hospital";
import { ActionForm } from "@/components/client";
import { Card, Hidden, PageHead, Status, Table } from "@/components/ui";

export const metadata = { title: "Rooms" };
export default async function Rooms() {
  await staff("manage_rooms");
  const { t } = await getT();
  const rows = await q("SELECT r.*, d.department_name, f.facility_name, (SELECT count(*) FROM beds b WHERE b.room_id = r.room_id AND b.deleted_at IS NULL) AS beds FROM rooms r LEFT JOIN departments d USING (department_id) LEFT JOIN facilities f ON f.facility_id = r.facility_id ORDER BY facility_name, department_name, room_number");
  return (
    <><PageHead title={t("Rooms")} sub="Take a room out of service for cleaning or repair." />
      <Card flush><Table caption="Rooms" head={["Room", "Type", "Where", "Beds", "Status", ""]} rows={rows.map((r) => [<strong key="n">{r.room_number}</strong>, r.room_type, [r.department_name, r.facility_name].filter(Boolean).join(", "), r.beds || "None", <Status key="s" value={r.status} label={r.status === "Maintenance" ? "Out of service" : r.status === "Occupied" ? "In use" : "Ready"} />,
        r.status !== "Occupied" && <ActionForm key="a" inline tone="plain" action={setRoom} submit={r.status === "Maintenance" ? "Back in service" : "Take out of service"}><Hidden name="room" value={r.room_id} /><Hidden name="to" value={r.status === "Maintenance" ? "Available" : "Maintenance"} /></ActionForm>])} /></Card></>
  );
}
