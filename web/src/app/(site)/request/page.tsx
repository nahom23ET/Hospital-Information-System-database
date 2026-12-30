import type { Metadata } from "next";
import Link from "next/link";
import { getSession } from "@/lib/auth";
import { q } from "@/lib/db";
import { getT } from "@/lib/i18n";
import { today } from "@/lib/format";
import { DEPARTMENTS, publicDoctors, slug } from "@/lib/site";
import { requestVisit } from "@/actions/public";
import { ActionForm } from "@/components/client";
import { Area, Card, Hidden, Input, Note, PageHead, Pair, Select, Stack } from "@/components/ui";

export const metadata: Metadata = { title: "Request an appointment" };
export default async function Request({ searchParams }: { searchParams: Promise<{ sent?: string; provider?: string; department?: string; kind?: string }> }) {
  const { t, lang } = await getT();
  const [sp, me, doctors] = [await searchParams, await getSession(), await publicDoctors()];
  const doctor = doctors.find((d) => String(d.provider_id) === sp.provider);
  const deps = await q("SELECT department_id, department_name FROM departments WHERE facility_id = 1 AND department_name = ANY($1)", [DEPARTMENTS.map((d) => d.name)]);
  const chosen = deps.find((d) => slug(d.department_name) === sp.department);
  if (/^\d{1,9}$/.test(sp.sent ?? "")) {
    return (
      <div className="mx-auto max-w-2xl px-4 py-12 sm:px-6">
        <PageHead title={t("We have your request")} sub={t("Your request number is {n}.", { n: sp.sent! })} />
        <Card title={t("What happens next")}><ol className="grid list-decimal gap-2 pl-5"><li>{t("Our front desk reads your request.")}</li><li>{t("We look for a doctor and a time that fit.")}</li><li>{t("We call you to agree on the time.")}</li></ol>
          <p className="mt-4 text-muted">{t("This is a demo, so nobody will really call. To see the other side, sign in as the front desk and open Requests.")}</p>
          <div className="mt-4 flex flex-wrap gap-2"><Link className="btn btn-primary" href="/login">{t("Sign in")}</Link><Link className="btn btn-plain" href="/">{t("Back to the home page")}</Link></div></Card>
      </div>
    );
  }
  return (
    <div className="mx-auto max-w-2xl px-4 py-10 sm:px-6">
      <PageHead title={t("Request an appointment")} sub={doctor ? t("With {name}", { name: doctor.provider_name }) : t("No account needed. We call you back.")} />
      <Stack>
        <Note tone="warn"><strong>{t("Use made-up details.")}</strong> {t("Anyone who tries this demo can read what you write here.")}</Note>
        {me?.kind === "patient" && <Note>{t("You are signed in, so you can pick a time yourself.")} <Link className="link" href={`/portal/appointments/new${doctor ? `?provider=${doctor.provider_id}` : ""}`}>{t("Book an appointment")}</Link></Note>}
        <Card>
          <ActionForm action={requestVisit} submit={t("Send my request")} busy={t("Sending…")}>
            <Pair><Input label={t("Full name")} name="name" required maxLength={150} autoComplete="off" /><Input label={t("Date of birth")} name="dob" type="date" required min="1900-01-01" max={today()} /></Pair>
            <Input label={t("Phone")} name="phone" type="tel" required maxLength={50} autoComplete="off" />
            {doctor ? <Hidden name="provider" value={doctor.provider_id} />
              : <Select label={t("Department")} name="department" optional={t("optional")} placeholder={t("I'm not sure")} defaultValue={chosen?.department_id ?? ""} options={deps.map((d) => ({ value: d.department_id, label: t(d.department_name) })).sort((a, b) => a.label.localeCompare(b.label, lang))} />}
            <Area label={t("What do you need help with?")} name="reason" required maxLength={500} rows={3} />
            <Pair>
              <Select label={t("Best time")} name="time" required defaultValue="Any" options={[{ value: "Any", label: t("Any time") }, { value: "Morning", label: t("Morning") }, { value: "Afternoon", label: t("Afternoon") }]} />
              <Select label={t("Type of visit")} name="kind" required defaultValue={sp.kind === "Video" ? "Video" : "In person"} options={[{ value: "In person", label: t("In person") }, { value: "Video", label: t("By video") }]} />
            </Pair>
            <div hidden><label>Website<input name="website" tabIndex={-1} autoComplete="off" /></label></div>
          </ActionForm>
        </Card>
        <p className="text-muted">{t("In an emergency, call 911.")}</p>
      </Stack>
    </div>
  );
}
