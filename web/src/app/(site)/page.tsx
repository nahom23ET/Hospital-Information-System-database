import Link from "next/link";
import { ArrowRight, CalendarPlus, KeyRound, Tag, Video } from "lucide-react";
import { getSession } from "@/lib/auth";
import { getT } from "@/lib/i18n";
import { DEPARTMENTS, publicDoctors, slug } from "@/lib/site";
import { nextOpen } from "@/lib/slots";
import { Initials, when } from "@/components/doctor-card";
import { LoginForm } from "@/app/login/form";

export default async function Home() {
  const [{ t, lang }, me, doctors] = [await getT(), await getSession(), await publicDoctors()];
  const open = await nextOpen(doctors.map((d) => d.provider_id));
  // The soonest doctor of four different departments.
  const soon = doctors.filter((d) => open.get(d.provider_id)).sort((a, b) => open.get(a.provider_id)!.localeCompare(open.get(b.provider_id)!))
    .filter((d, i, all) => all.findIndex((x) => x.department_name === d.department_name) === i).slice(0, 4);
  const tasks = [
    { href: "/request", icon: CalendarPlus, title: t("Request an appointment"), text: t("No account needed. We call you back.") },
    { href: me?.kind === "patient" ? "/portal/appointments/new" : "/request?kind=Video", icon: Video, title: t("See a doctor by video"), text: t("Visit from home, with a waiting room online.") },
    { href: "/prices", icon: Tag, title: t("Check a price"), text: t("See what a visit or a scan would cost you.") },
    { href: me ? (me.kind === "staff" ? "/staff" : "/portal") : "/login", icon: KeyRound, title: me?.kind === "staff" ? t("Staff area") : t("Patient portal"), text: t("Results, bills, messages and medications.") },
  ];
  return (
    <>
      <section className="relative overflow-hidden bg-hero text-white">
        <svg aria-hidden viewBox="0 0 28 28" className="pointer-events-none absolute -right-24 -top-32 size-[38rem] opacity-[0.07]"><path d="M11.5 6h5v5.5H22v5h-5.5V22h-5v-5.5H6v-5h5.5z" fill="currentColor" /></svg>
        <div className="relative mx-auto grid max-w-6xl gap-10 px-4 py-12 sm:px-6 lg:grid-cols-[1.15fr_1fr] lg:items-center lg:py-20">
          <div>
            <h1 className="text-4xl font-bold leading-[1.1] sm:text-5xl">{t("Find the right doctor, and see them soon")}</h1>
            <p className="mt-4 max-w-xl text-lg text-white/90">{t("Search by name, department or what is bothering you.")}</p>
            <form action="/doctors" role="search" className="mt-6 flex max-w-xl flex-wrap gap-2">
              <label className="sr-only" htmlFor="find">{t("Search doctors and departments")}</label>
              <input id="find" name="q" type="search" className="input min-w-52 flex-1" placeholder={t("Headaches, cardiology, Wilson…")} />
              <button className="btn border-white bg-white text-[#0a4b55] hover:bg-white/90">{t("Search")}</button>
            </form>
          </div>
          <section aria-labelledby="soon" className="rounded-2xl bg-surface p-5 text-ink">
            <h2 id="soon" className="text-lg font-bold">{t("Next open times")}</h2>
            <ul className="mt-2 divide-y divide-line">
              {soon.map((d) => (
                <li key={d.provider_id} className="relative flex items-center gap-3 py-3">
                  <Initials name={d.provider_name} />
                  <p className="min-w-0 flex-1 leading-snug"><strong className="block">{when(open.get(d.provider_id), t, lang)}</strong><Link className="text-muted after:absolute after:inset-0" href={`/doctors/${d.provider_id}`}>{d.provider_name}, {t(d.department_name)}</Link></p>
                  <ArrowRight aria-hidden size={20} className="shrink-0 text-primary" />
                </li>
              ))}
            </ul>
            <Link className="link mt-2 inline-block py-1" href="/doctors">{t("See all doctors")}</Link>
          </section>
        </div>
      </section>
      <div className="mx-auto grid max-w-6xl gap-14 px-4 py-12 sm:px-6">
        <section aria-labelledby="tasks">
          <h2 id="tasks" className="text-2xl font-bold">{t("What do you want to do?")}</h2>
          <ul className="mt-5 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {tasks.map((x) => <li key={x.title} className="card relative p-5 hover:border-primary"><x.icon aria-hidden size={28} className="text-primary" /><h3 className="mt-3 text-lg font-bold"><Link className="after:absolute after:inset-0" href={x.href}>{x.title}</Link></h3><p className="mt-1 text-muted">{x.text}</p></li>)}
          </ul>
        </section>
        <section aria-labelledby="deps">
          <div className="flex flex-wrap items-end justify-between gap-2"><h2 id="deps" className="text-2xl font-bold">{t("Departments")}</h2><Link className="link py-1" href="/departments">{t("See all departments")}</Link></div>
          <ul className="mt-5 grid gap-x-8 sm:grid-cols-2 lg:grid-cols-3">
            {DEPARTMENTS.slice(0, 9).map((d) => (
              <li key={d.name} className="relative flex gap-4 border-t border-line py-4 hover:border-primary"><d.icon aria-hidden size={24} className="mt-0.5 shrink-0 text-primary" /><div><h3 className="font-bold"><Link className="after:absolute after:inset-0" href={`/departments/${slug(d.name)}`}>{t(d.name)}</Link></h3><p className="text-sm text-muted">{t(d.helps)}</p></div></li>
            ))}
          </ul>
        </section>
        {!me && (
          <section aria-labelledby="try" className="rounded-2xl bg-primary-soft p-6 sm:p-8">
            <h2 id="try" className="text-2xl font-bold">{t("Look behind the front desk")}</h2>
            <p className="mb-5 mt-2 max-w-2xl">{t("This is a working demo. Sign in with one click to see the hospital from each side.")}</p>
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
              {[["Patient", "william.jackson", "William Jackson"], ["Doctor", "james.wilson", "James Wilson"], ["Nurse", "ava.rodriguez", "Ava Rodriguez"], ["Front desk", "brianna.morris", "Brianna Morris"]].map(([role, user, name]) => <LoginForm key={user} quick={{ user, role: t(role), name }} />)}
            </div>
            <Link className="link mt-4 inline-block py-1" href="/login">{t("See all the roles")}</Link>
          </section>
        )}
      </div>
    </>
  );
}
