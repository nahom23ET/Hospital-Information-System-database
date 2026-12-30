import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { setAccount, setRole } from "@/actions/hospital";
import { ActionForm, FormDialog } from "@/components/client";
import { Card, Hidden, PageHead, Select, Stack, Status, Table } from "@/components/ui";

export const metadata = { title: "Accounts" };
export default async function Users() {
  const me = await staff("view_users");
  const { t } = await getT();
  const [rows, roles] = await Promise.all([
    q("SELECT u.user_id, u.username, u.account_status, e.first_name || ' ' || e.last_name AS name, p.position_name, r.role_id, r.role_name FROM users u JOIN employees e USING (employee_id) LEFT JOIN positions p USING (position_id) LEFT JOIN user_roles ur USING (user_id) LEFT JOIN roles r USING (role_id) ORDER BY e.last_name, e.first_name"),
    q("SELECT r.role_id, r.role_name, count(p.permission_id) AS n, string_agg(replace(p.permission_name, '_', ' '), ', ' ORDER BY p.permission_name) AS perms FROM roles r LEFT JOIN role_permissions rp USING (role_id) LEFT JOIN permissions p USING (permission_id) WHERE r.role_name <> 'Patient' GROUP BY 1, 2 ORDER BY 2"),
  ]);
  const options = roles.filter((r) => r.role_name !== "Super Admin" || me.role.includes("Super Admin")).map((r) => ({ value: r.role_id as number, label: r.role_name as string }));
  return <><PageHead title={t("Accounts")} sub="A role decides which pages someone sees and what they can change." />
    <Stack><Card title="Staff accounts" flush><Table caption="Staff accounts" head={["Name", "Username", "Role", "Status", ""]} rows={rows.map((u) => [<><strong>{u.name}</strong><span className="block text-sm text-muted">{u.position_name}</span></>, u.username, u.role_name, <Status key="s" value={u.account_status} />, u.user_id !== me.userId && <div key="a" className="flex flex-wrap gap-2">{me.perms.has("assign_roles") && <FormDialog small open={<>Change role<span className="sr-only"> of {u.name}</span></>} title={`Role of ${u.name}`} action={setRole} submit="Save"><Hidden name="id" value={u.user_id} /><Select label="Role" name="role" required defaultValue={u.role_id ?? ""} options={options} /></FormDialog>}{me.perms.has("edit_users") && <ActionForm inline tone="plain" action={setAccount} submit={u.account_status === "Active" ? "Lock" : "Unlock"} confirm={u.account_status === "Active" ? "Lock it?" : undefined}><Hidden name="id" value={u.user_id} /><Hidden name="to" value={u.account_status === "Active" ? "Locked" : "Active"} /></ActionForm>}</div>])} /></Card>
      <Card title="What each role can do"><ul className="grid gap-2">{roles.map((r) => <li key={r.role_id}><details><summary className="cursor-pointer py-1 font-semibold">{r.role_name} <span className="font-normal text-muted">({r.n})</span></summary><p className="max-w-prose pb-2 text-muted">{r.perms ?? "Nothing yet"}</p></details></li>)}</ul></Card></Stack></>;
}
