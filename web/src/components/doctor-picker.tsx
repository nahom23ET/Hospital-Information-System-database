"use client";
import { useState } from "react";

type Doctor = { id: number; name: string; department: string };

/** Choosing a department narrows the doctors at once. "All departments" lists every doctor under their department. */
export function DoctorPicker({ doctors, department, provider, t }: {
  doctors: Doctor[]; department: string; provider: string; t: { department: string; all: string; doctor: string; choose: string };
}) {
  const [dep, setDep] = useState(department);
  const [doc, setDoc] = useState(provider);
  const names = [...new Set(doctors.map((d) => d.department))];
  const list = (n: string) => doctors.filter((d) => d.department === n).map((d) => <option key={d.id} value={d.id}>{d.name}</option>);
  return (
    <>
      <div>
        <label className="label" htmlFor="f-department">{t.department}</label>
        {/* The form reloads when a doctor is picked, so a department change stays here. */}
        <select className="input" id="f-department" name="department" value={dep} onChange={(e) => {
          e.stopPropagation();
          const next = e.target.value;
          setDep(next);
          if (next && !doctors.some((d) => String(d.id) === doc && d.department === next)) setDoc("");
        }}>
          <option value="">{t.all}</option>
          {names.map((n) => <option key={n}>{n}</option>)}
        </select>
      </div>
      <div>
        <label className="label" htmlFor="f-provider">{t.doctor}</label>
        <select className="input" id="f-provider" name="provider" required value={doc} onChange={(e) => setDoc(e.target.value)}>
          <option value="">{t.choose}</option>
          {dep ? list(dep) : names.map((n) => <optgroup key={n} label={n}>{list(n)}</optgroup>)}
        </select>
      </div>
    </>
  );
}
