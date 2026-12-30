import type { Option } from "./ui";
import { FormDialog } from "./client";
import { Area, Hidden, Input, Note, Pair, Select } from "./ui";
import { orderMedication, prescribe } from "@/actions/care";

const ROUTES = [["PO", "By mouth"], ["IV", "Into a vein"], ["IM", "Into a muscle"], ["SubQ", "Under the skin"], ["SL", "Under the tongue"], ["INH", "Inhaled"], ["Topical", "On the skin"]].map(([value, label]) => ({ value, label: `${label} (${value})` }));
const TIMES = [["Daily", "Once a day"], ["BID", "Twice a day"], ["TID", "Three times a day"], ["QID", "Four times a day"], ["Nightly", "Every night"], ["Q6H", "Every 6 hours"], ["Q8H", "Every 8 hours"], ["Q4H PRN", "Every 4 hours if needed"], ["Q6H PRN", "Every 6 hours if needed"], ["Q8H PRN", "Every 8 hours if needed"]].map(([value, label]) => ({ value, label: `${label} (${value})` }));

/** For home: goes to the pharmacy. In hospital: goes to the nurses. Both run the same safety check. */
export function MedicationForm({ kind, visit, meds, allergies }: { kind: "home" | "hospital"; visit: number; meds: Option[]; allergies: string[] }) {
  const home = kind === "home";
  return (
    <FormDialog open={home ? "Prescribe for home" : "Order for this stay"} title={home ? "Prescribe a medication" : "Order a medication"} action={home ? prescribe : orderMedication} submit={home ? "Prescribe" : "Order"} tone="primary"
      intro={<Note tone={allergies.length ? "bad" : "info"}>{allergies.length ? <strong>Allergies: {allergies.join(", ")}</strong> : "No known allergies."} Allergies, other drugs, genes and duplicates are checked when you save.</Note>}>
      <Hidden name="visit" value={visit} />
      <Select label="Medication" name="medication" required placeholder="Choose a medication" options={meds} />
      <Pair><Input label="Dose" name="dose" required maxLength={50} placeholder="500 mg" /><Select label="How it is given" name="route" required defaultValue="PO" options={ROUTES} /></Pair>
      <Pair><Select label="How often" name="frequency" required defaultValue="Daily" options={TIMES} />{home ? <Input label="Quantity" name="quantity" required maxLength={50} placeholder="30 tablets" /> : <span />}</Pair>
      {home && <><Pair><Input label="Refills" name="refills" type="number" min={0} max={12} required defaultValue={0} /><Input label="Last day" name="until" type="date" /></Pair><Input label="Instructions for the patient" name="instructions" maxLength={1000} placeholder="Take with food" /></>}
      <Area label="Reason to go ahead" name="reason" rows={2} maxLength={255} hint="Only if the safety check stops you and this drug is still right." />
    </FormDialog>
  );
}
