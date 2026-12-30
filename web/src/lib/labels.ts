import type { Labels } from "@/components/shell";
import type { T } from "./i18n";

export const shellLabels = (t: T): Labels => ({
  menu: t("Menu"), close: t("Close"), signOut: t("Sign out"), display: t("Display and language"), theme: t("Colors"), light: t("Light"), dark: t("Dark"), system: t("Match my device"),
  textSize: t("Text size"), normal: t("Normal"), large: t("Large"), xlarge: t("Very large"), language: t("Language"), skip: t("Skip to the page content"),
  demo: t("Demo with made-up people. Not for real patients or real medical decisions."), main: t("Main menu"),
});
