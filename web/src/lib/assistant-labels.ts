import type { T } from "./i18n";

export const assistantLabels = (t: T, kind: "patient" | "staff") => ({
  open: t("Ask the assistant"), title: t("Assistant"), close: t("Close"), send: t("Send"), thinking: t("Looking that up…"), placeholder: t("Type a question"), failed: t("The assistant could not answer. Try again."),
  hello: kind === "patient"
    ? t("I can look things up in your record. I can't give medical advice. In an emergency, call 911.")
    : t("I can look things up in the records your role can see. Check anything important in the chart."),
  examples: kind === "patient"
    ? [t("When is my next appointment?"), t("What do I owe?"), t("What are my latest test results?"), t("What medications do I take?")]
    : [t("What needs my attention?"), t("Who is on the schedule today?"), t("How many beds are free?"), t("Find the patient William Jackson")],
});
export type AssistantLabels = ReturnType<typeof assistantLabels>;
