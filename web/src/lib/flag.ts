/** Works out high or low from the usual range, so nobody has to type it. */
export function flagFor(value: string, range: string | null): "Normal" | "High" | "Low" {
  const v = Number(value), ref = (range ?? "").trim();
  const between = ref.match(/^(-?[\d.]+)\s*-\s*([\d.]+)$/), limit = ref.match(/^([<>])(=?)\s*([\d.]+)$/);
  if (Number.isFinite(v)) {
    if (between) return v < Number(between[1]) ? "Low" : v > Number(between[2]) ? "High" : "Normal";
    if (limit) {
      const n = Number(limit[3]), at = v === n && !limit[2];
      if (limit[1] === "<") return v > n || at ? "High" : "Normal";
      return v < n || at ? "Low" : "Normal";
    }
    if (/^\d+$/.test(ref)) return v > Number(ref) ? "High" : "Normal";
  }
  // Ranges in words, such as "Negative" or "No Growth": anything else stands out.
  return ref && !between && !limit && value.toLowerCase() !== ref.toLowerCase() ? "High" : "Normal";
}
