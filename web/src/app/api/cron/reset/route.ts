import { timingSafeEqual } from "node:crypto";
import { resetDatabase } from "../../../../../db/setup.mjs";

export const maxDuration = 60;

// Vercel calls this every night with the secret. It puts the demo data back.
export async function GET(req: Request) {
  const want = Buffer.from(`Bearer ${process.env.CRON_SECRET ?? ""}`);
  const got = Buffer.from(req.headers.get("authorization") ?? "");
  if (!process.env.CRON_SECRET || want.length !== got.length || !timingSafeEqual(want, got)) return new Response("Not allowed", { status: 401 });
  await resetDatabase(process.env.DATABASE_URL_UNPOOLED || process.env.POSTGRES_URL_NON_POOLING || process.env.DATABASE_URL!);
  return Response.json({ ok: true });
}
