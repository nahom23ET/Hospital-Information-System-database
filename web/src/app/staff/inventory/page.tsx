import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { day, dayTime, money } from "@/lib/format";
import { getT } from "@/lib/i18n";
import type { Search } from "@/lib/options";
import { adjustStock, receiveGoods } from "@/actions/hospital";
import { FormDialog } from "@/components/client";
import { Badge, Card, Hidden, Input, PageHead, Pair, Select, Status, Table, Tabs } from "@/components/ui";

export const metadata = { title: "Supplies" };
export default async function Inventory({ searchParams }: { searchParams: Search }) {
  await staff("manage_inventory");
  const { t } = await getT();
  const asked = (await searchParams).view, view = asked === "orders" || asked === "history" ? asked : "stock";
  return (
    <><PageHead title={t("Supplies")} />
      <Tabs label="Supplies" current={view} items={[{ key: "stock", label: "Stock", href: "?" }, { key: "orders", label: "Deliveries", href: "?view=orders" }, { key: "history", label: "Changes", href: "?view=history" }]} />
      {view === "stock" ? <Stock /> : view === "orders" ? <Orders /> : <Moves />}</>
  );
}
async function Stock() {
  const rows = await q(`SELECT s.*, i.item_name, i.sku, i.category, i.unit_of_measure, i.reorder_level, f.facility_name, sum(quantity_on_hand) FILTER (WHERE coalesce(expiration_date, current_date) >= current_date) OVER (PARTITION BY s.item_id, s.facility_id) AS usable,
      expiration_date < current_date AS expired, expiration_date < current_date + 60 AS soon FROM inventory_stock s JOIN inventory_items i USING (item_id) JOIN facilities f USING (facility_id) ORDER BY i.item_name, f.facility_name, expiration_date`);
  return <Card flush><Table caption="Stock" head={["Item", "Where", "Lot", "Expires", "On hand", ""]} rows={rows.map((s) => [<><strong>{s.item_name}</strong><span className="block text-sm text-muted">{s.sku}, {s.category}</span></>, s.facility_name, s.lot_number, <>{day(s.expiration_date)} {s.expired ? <Badge tone="bad">Expired</Badge> : s.soon ? <Badge tone="warn">Soon</Badge> : null}</>,
    <><strong className="num">{Number(s.quantity_on_hand)}</strong> {s.unit_of_measure} {Number(s.usable ?? 0) <= s.reorder_level && <Badge tone="warn">Reorder at {s.reorder_level}</Badge>}</>,
    <FormDialog key="a" small open={<>Change<span className="sr-only"> {s.item_name}, lot {s.lot_number}</span></>} title={`${s.item_name}, lot ${s.lot_number}`} action={adjustStock} submit="Save"><Hidden name="stock" value={s.stock_id} /><Pair><Select label="What happened" name="kind" required defaultValue="Use" options={[{ value: "Use", label: "Used" }, { value: "Waste", label: "Thrown away" }, { value: "Adjustment", label: "Count correction" }]} /><Input label="How many" name="change" type="number" required hint="For a correction you can use a minus." /></Pair><Input label="Note" name="notes" maxLength={255} /></FormDialog>])} /></Card>;
}
async function Orders() {
  const rows = await q("SELECT i.*, o.po_number, o.ordered_on, o.status, s.supplier_name, f.facility_name, it.item_name FROM purchase_order_items i JOIN purchase_orders o USING (purchase_order_id) JOIN suppliers s USING (supplier_id) JOIN facilities f USING (facility_id) JOIN inventory_items it USING (item_id) ORDER BY (o.status IN ('Ordered', 'Partly Received')) DESC, o.ordered_on DESC, o.po_number LIMIT 200");
  return <Card flush><Table caption="Purchase orders" head={["Order", "Item", "Received", "Cost", "Status", ""]} rows={rows.map((r) => [<><strong>{r.po_number}</strong><span className="block text-sm text-muted">{r.supplier_name}, {day(r.ordered_on)}</span></>, <>{r.item_name}<span className="block text-sm text-muted">for {r.facility_name}</span></>, `${r.quantity_received} of ${r.quantity_ordered}`, money(r.unit_cost * r.quantity_ordered), <Status key="s" value={r.status} />,
    ["Ordered", "Partly Received"].includes(r.status) && r.quantity_received < r.quantity_ordered && <FormDialog key="a" small tone="primary" open={<>Receive<span className="sr-only"> {r.item_name}</span></>} title={`Receive ${r.item_name}`} action={receiveGoods} submit="Add to stock"><Hidden name="item" value={r.po_item_id} /><Input label="How many arrived" name="quantity" type="number" min={1} max={r.quantity_ordered - r.quantity_received} required defaultValue={r.quantity_ordered - r.quantity_received} /><Pair><Input label="Lot number" name="lot" maxLength={50} /><Input label="Expires" name="expires" type="date" /></Pair></FormDialog>])} /></Card>;
}
async function Moves() {
  const rows = await q("SELECT t.*, i.item_name, s.lot_number, e.first_name || ' ' || e.last_name AS by FROM inventory_transactions t JOIN inventory_stock s USING (stock_id) JOIN inventory_items i USING (item_id) LEFT JOIN employees e ON e.employee_id = t.performed_by_employee_id ORDER BY performed_at DESC, transaction_id DESC LIMIT 100");
  return <Card flush><Table caption="Stock changes" head={["When", "Item", "Change", "Kind", "By", "Note"]} rows={rows.map((r) => [dayTime(r.performed_at), `${r.item_name}, lot ${r.lot_number}`, <strong key="n" className="num">{r.quantity_change > 0 ? "+" : ""}{Number(r.quantity_change)}</strong>, r.transaction_type, r.by, r.notes])} /></Card>;
}
