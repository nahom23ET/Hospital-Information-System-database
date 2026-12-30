import { switchRecord } from "@/actions/portal";
import type { Patient } from "@/lib/auth";
import type { T } from "@/lib/i18n";

/** Lets a caregiver change whose record the portal shows. It stays on top of every page, so the answer to "whose is this?" is always in view. */
export function RecordSwitch({ me, t }: { me: Patient; t: T }) {
  const all = [{ ...me.own, relationship: "" }, ...me.people];
  return (
    <section aria-label={t("Whose record")} className={`no-print mb-6 rounded-xl border px-4 py-3 ${me.caring ? "border-primary bg-primary-soft" : "border-line bg-surface"}`}>
      <form action={switchRecord} className="flex flex-wrap items-center gap-2">
        <span className="mr-1 font-semibold">{t("Showing the record of")}</span>
        {all.map((x) => {
          const on = x.patientId === me.patientId;
          return <button key={x.patientId} name="patient" value={x.patientId} aria-pressed={on} className={`btn btn-sm ${on ? "btn-primary" : "btn-plain"}`}>{x.relationship ? x.name : t("{name} (you)", { name: x.name })}</button>;
        })}
      </form>
      {me.caring && <p className="mt-2 text-sm">{t("Everything you book, pay or write here is for {name}. Messages are signed with your name.", { name: me.name })}</p>}
    </section>
  );
}
