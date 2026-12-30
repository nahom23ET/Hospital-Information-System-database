import Link from "next/link";
import { getSession } from "@/lib/auth";
import { getPrefs, getT } from "@/lib/i18n";
import { shellLabels } from "@/lib/labels";
import { DisplaySettings, Mark } from "@/components/shell";
import { SiteNav } from "@/components/site-nav";

export default async function SiteLayout({ children }: { children: React.ReactNode }) {
  const [{ t }, prefs, me] = [await getT(), await getPrefs(), await getSession()];
  const l = shellLabels(t);
  const links = [{ href: "/departments", label: t("Departments") }, { href: "/doctors", label: t("Doctors") }, { href: "/prices", label: t("Prices") }];
  const door = me ? { href: me.kind === "staff" ? "/staff" : "/portal", label: me.kind === "staff" ? t("Staff area") : t("My portal") } : { href: "/login", label: t("Sign in") };
  return (
    <div className="flex min-h-dvh flex-col">
      <a href="#main" className="btn btn-primary fixed left-3 top-3 z-50 -translate-y-24 focus:translate-y-0">{l.skip}</a>
      <aside aria-label={t("About this demo")} className="no-print bg-warn-soft px-4 py-1.5 text-center text-sm font-semibold text-warn">{l.demo}</aside>
      <header className="app-bar border-b border-line bg-surface">
        <div className="mx-auto flex max-w-6xl flex-wrap items-center gap-x-6 gap-y-1 px-4 py-3 sm:px-6">
          <Link href="/" className="mr-auto flex min-h-11 items-center gap-2 text-lg font-bold"><Mark />{t("Main Hospital")}</Link>
          <SiteNav label={t("Main menu")} links={links} />
          <div className="flex items-center gap-2"><DisplaySettings prefs={prefs} t={l} compact /><Link href={door.href} className="btn btn-primary btn-sm">{door.label}</Link></div>
        </div>
      </header>
      <main id="main" tabIndex={-1} className="flex-1 outline-none">{children}</main>
      <footer className="border-t border-line bg-surface">
        <div className="mx-auto grid max-w-6xl gap-6 px-4 py-8 sm:grid-cols-[2fr_1fr_1fr] sm:px-6">
          <div><p className="flex items-center gap-2 font-bold"><Mark />{t("Main Hospital")}</p><p className="mt-3 max-w-md text-muted">{t("In a real emergency, call 911. This hospital, its doctors and its patients are made up for a portfolio project.")}</p></div>
          <ul className="grid content-start gap-1">{links.map((x) => <li key={x.href}><Link className="link inline-block py-1" href={x.href}>{x.label}</Link></li>)}</ul>
          <ul className="grid content-start gap-1"><li><Link className="link inline-block py-1" href="/request">{t("Request an appointment")}</Link></li><li><Link className="link inline-block py-1" href={door.href}>{door.label}</Link></li></ul>
        </div>
      </footer>
    </div>
  );
}
