import Link from "next/link";
import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { patients, type Search } from "@/lib/options";
import { WALK_IN } from "@/lib/waiting";
import { checkInWalkIn } from "@/actions/hospital";
import { ActionForm } from "@/components/client";
import { Area, Card, PageHead, Pair, Select } from "@/components/ui";

export const metadata = { title: "Check in a walk-in" };
export default async function WalkIn({ searchParams }: { searchParams: Search }) {
  const me = await staff("edit_patients");
  const { patient } = await searchParams;
  const [people, places] = await Promise.all([patients(), q("SELECT min(department_id) AS value, department_name AS label FROM departments WHERE department_name = ANY ($1) GROUP BY 2 ORDER BY array_position($1, department_name::text)", [WALK_IN])]);
  return (
    <>
      <PageHead title="Check in a walk-in" sub="For someone who comes without an appointment."><Link className="btn btn-plain" href="/staff/waiting">Back</Link></PageHead>
      <div className="max-w-2xl"><Card>
        <ActionForm action={checkInWalkIn} submit="Check in">
          <div><Select label="Patient" name="patient" required placeholder="Choose a patient" defaultValue={patient ?? ""} options={people} />
            {me.perms.has("create_patients") && <p className="mt-2">First time here? <Link className="link" href="/staff/patients/new?walkin=1">Register a new patient</Link></p>}</div>
          <Area label="Why they came" name="symptoms" required rows={3} maxLength={1000} placeholder="Chest pain since this morning" />
          <Pair><Select label="Where" name="department" required defaultValue={places[0]?.value} options={places as never} /><Select label="How urgent" name="triage" required defaultValue="Low" options={["Low", "Medium", "High"]} hint="The nurse can change this." /></Pair>
        </ActionForm>
      </Card></div>
    </>
  );
}
