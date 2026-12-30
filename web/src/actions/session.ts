"use server";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { signIn, signOut } from "@/lib/auth";
import type { Result } from "@/lib/action";
import { getT } from "@/lib/i18n";

export async function logIn(_: Result, fd: FormData): Promise<Result> {
  const { t } = await getT();
  const to = await signIn(String(fd.get("username") ?? "").slice(0, 100), String(fd.get("password") ?? "").slice(0, 200));
  if (!to) return { error: t("The username or password is not right."), at: Date.now() };
  redirect(to);
}

export async function logOut() {
  await signOut();
  redirect("/login");
}

const ALLOWED: Record<string, string[]> = { theme: ["light", "dark", "system"], text: ["normal", "large", "xlarge"], lang: ["en", "es", "fr"] };
export async function savePrefs(key: string, value: string) {
  if (!ALLOWED[key]?.includes(value)) return;
  (await cookies()).set(key, value, { path: "/", maxAge: 31536000, sameSite: "lax" });
}
