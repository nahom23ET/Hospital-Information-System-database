import { redirect } from "next/navigation";
import { getSession } from "@/lib/auth";

export default async function Start() {
  const s = await getSession();
  redirect(!s ? "/login" : s.kind === "staff" ? "/staff" : "/portal");
}
