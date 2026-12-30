import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getSession } from "@/lib/auth";
import { getPrefs, getT } from "@/lib/i18n";
import { shellLabels } from "@/lib/labels";
import { DisplaySettings, Mark } from "@/components/shell";
import { ACCOUNTS, MORE } from "@/lib/demo-accounts";
import { LoginForm } from "./form";

export const metadata: Metadata = { title: "Sign in" };

export default async function Login() {
  const s = await getSession();
  if (s) redirect(s.kind === "staff" ? "/staff" : "/portal");
  const [{ t }, prefs] = [await getT(), await getPrefs()];
  return (
    <div className="grid min-h-dvh lg:grid-cols-[minmax(24rem,30rem)_minmax(0,1fr)]">
      <div className="flex flex-col bg-surface px-6 py-6 sm:px-10">
        <header className="flex items-center justify-between gap-3">
          <Link href="/" className="flex items-center gap-2 text-lg font-bold"><Mark />{t("Main Hospital")}</Link>
          <DisplaySettings prefs={prefs} t={shellLabels(t)} />
        </header>
        <main id="main" className="my-auto py-10">
          <h1 className="text-3xl font-bold">{t("Sign in")}</h1>
          <p className="mb-6 mt-2 text-muted">{t("Patients and staff use the same page.")}</p>
          <LoginForm labels={{ user: t("Username"), pass: t("Password"), go: t("Sign in"), busy: t("Signing in…"), show: t("Show password") }} />
        </main>
      </div>
      <section aria-labelledby="demo" className="px-6 py-10 sm:px-10 lg:self-center">
        <h2 id="demo" className="text-xl font-bold">{t("Try the demo")}</h2>
        <p className="mb-5 mt-1 max-w-2xl text-muted">{t("Every person and record here is made up. Pick a role to sign in. You can change anything: the demo resets every night.")}</p>
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3 xl:grid-cols-4">
          {ACCOUNTS.map(([role, user, name]) => <LoginForm key={user} quick={{ user, role: t(role), name }} />)}
        </div>
        <details className="mt-5">
          <summary className="link w-fit cursor-pointer">{t("More staff roles")}</summary>
          <div className="mt-3 grid grid-cols-2 gap-2.5 sm:grid-cols-3 xl:grid-cols-4">
            {MORE.map(([role, user]) => <LoginForm key={user} quick={{ user, role: t(role), name: user.split(".").map((w) => w[0].toUpperCase() + w.slice(1)).join(" ") }} />)}
          </div>
        </details>
        <p className="mt-5 text-sm text-muted">{t("The password for every demo account is")} <code className="font-semibold text-ink">demo1234</code></p>
      </section>
    </div>
  );
}
