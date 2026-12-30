import { staff } from "@/lib/auth";
import { one, q } from "@/lib/db";
import type { Search } from "@/lib/options";
import { today } from "@/lib/format";
import { createPatient } from "@/actions/care";
import { ActionForm } from "@/components/client";
import { Card, Hidden, Input, PageHead, Pair, Select } from "@/components/ui";

export const metadata = { title: "Register a patient" };
export default async function NewPatient({ searchParams }: { searchParams: Search }) {
  await staff("create_patients");
  const plans = await q("SELECT insurance_id AS value, concat_ws(' ', payer_name, plan_name) AS label FROM insurance_plans ORDER BY 2");
  const { request, walkin } = await searchParams;
  const r = /^\d{1,9}$/.test(request ?? "") ? await one("SELECT * FROM appointment_requests WHERE request_id = $1 AND status = 'New'", [request]) : undefined;
  const [first = "", ...rest] = (r?.full_name ?? "").split(" ");
  return (
    <>
      <PageHead title="Register a patient" sub="Use made-up details only. This is a demo." />
      <div className="max-w-2xl"><Card>
        <ActionForm action={createPatient} submit={r ? "Register and choose a time" : walkin ? "Register and check in" : "Register"}>
          {walkin && <Hidden name="walkin" value="1" />}
          {r && <Hidden name="request" value={r.request_id} />}
          <Pair><Input label="First name" name="first" required defaultValue={first} maxLength={100} /><Input label="Last name" name="last" required defaultValue={rest.join(" ")} maxLength={100} /></Pair>
          <Pair><Input label="Date of birth" name="dob" type="date" required defaultValue={r?.dob} max={today()} /><Select label="Sex" name="sex" required placeholder="Choose" options={[{ value: "F", label: "Female" }, { value: "M", label: "Male" }, "Other"]} /></Pair>
          <Pair><Input label="Phone" name="phone" type="tel" defaultValue={r?.phone} maxLength={50} /><Select label="Preferred language" name="language" required defaultValue={r?.preferred_language ?? "English"} options={["English", "Spanish", "French", "Other"]} /></Pair>
          <Pair><Select label="Insurance" name="insurance" placeholder="No insurance" options={plans as never} /><Input label="Policy number" name="policy" maxLength={100} hint="Needed when there is insurance." /></Pair>
        </ActionForm>
      </Card></div>
    </>
  );
}
