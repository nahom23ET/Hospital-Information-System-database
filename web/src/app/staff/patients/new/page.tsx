import { staff } from "@/lib/auth";
import { q } from "@/lib/db";
import { today } from "@/lib/format";
import { createPatient } from "@/actions/care";
import { ActionForm } from "@/components/client";
import { Card, Input, PageHead, Pair, Select } from "@/components/ui";

export const metadata = { title: "Register a patient" };
export default async function NewPatient() {
  await staff("create_patients");
  const plans = await q("SELECT insurance_id AS value, concat_ws(' ', payer_name, plan_name) AS label FROM insurance_plans ORDER BY 2");
  return (
    <>
      <PageHead title="Register a patient" sub="Use made-up details only. This is a demo." />
      <div className="max-w-2xl"><Card>
        <ActionForm action={createPatient} submit="Register">
          <Pair><Input label="First name" name="first" required maxLength={100} /><Input label="Last name" name="last" required maxLength={100} /></Pair>
          <Pair><Input label="Date of birth" name="dob" type="date" required max={today()} /><Select label="Sex" name="sex" required placeholder="Choose" options={[{ value: "F", label: "Female" }, { value: "M", label: "Male" }, "Other"]} /></Pair>
          <Pair><Input label="Phone" name="phone" type="tel" maxLength={50} /><Select label="Preferred language" name="language" required defaultValue="English" options={["English", "Spanish", "French", "Other"]} /></Pair>
          <Pair><Select label="Insurance" name="insurance" placeholder="No insurance" options={plans as never} /><Input label="Policy number" name="policy" maxLength={100} hint="Needed when there is insurance." /></Pair>
        </ActionForm>
      </Card></div>
    </>
  );
}
