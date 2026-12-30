import type { Metadata, Viewport } from "next";
import { Atkinson_Hyperlegible_Next } from "next/font/google";
import "./globals.css";
import { Announcer } from "@/components/client";
import { getPrefs } from "@/lib/i18n";

// Made by the Braille Institute for people with low vision.
const body = Atkinson_Hyperlegible_Next({ subsets: ["latin"], variable: "--font-body", display: "swap" });

export const metadata: Metadata = {
  title: { default: "Hospital Information System", template: "%s | Hospital Information System" },
  description: "A demo hospital app with a patient portal and staff tools. All people and records are made up.",
};
export const viewport: Viewport = { width: "device-width", initialScale: 1 };

// Runs before the page is drawn, so dark mode does not flash white.
const early = `(function(d){if(d.dataset.pref==="system")d.dataset.theme=matchMedia("(prefers-color-scheme: dark)").matches?"dark":"light"})(document.documentElement)`;

export default async function Root({ children }: { children: React.ReactNode }) {
  const { lang, theme, text } = await getPrefs();
  return (
    <html lang={lang} data-pref={theme} data-theme={theme === "system" ? "light" : theme} data-text={text} className={body.variable} suppressHydrationWarning>
      <head><script dangerouslySetInnerHTML={{ __html: early }} /></head>
      <body>{children}<Announcer /></body>
    </html>
  );
}
