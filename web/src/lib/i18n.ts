import "server-only";
import { cookies, headers } from "next/headers";
import { cache } from "react";
import { es } from "@/i18n/es";
import { fr } from "@/i18n/fr";

export type Lang = "en" | "es" | "fr";
export type T = (text: string, vars?: Record<string, string | number>) => string;
const BOOKS: Record<Lang, Record<string, string>> = { en: {}, es, fr };

/** Text is keyed by its English wording. A missing translation falls back to English. */
export function translator(lang: Lang): T {
  return (text, vars) => {
    const s = BOOKS[lang][text] ?? text;
    return vars ? s.replace(/\{(\w+)\}/g, (_, k) => String(vars[k] ?? "")) : s;
  };
}

export const getPrefs = cache(async () => {
  const jar = await cookies();
  const saved = jar.get("lang")?.value;
  const browser = (await headers()).get("accept-language")?.slice(0, 2);
  const lang = ([saved, browser].find((l) => l === "en" || l === "es" || l === "fr") ?? "en") as Lang;
  const theme = jar.get("theme")?.value ?? "system";
  const text = jar.get("text")?.value ?? "normal";
  return { lang, theme, text };
});

export async function getT() {
  const { lang } = await getPrefs();
  return { lang, t: translator(lang) };
}
