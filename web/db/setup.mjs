// Creates the demo database, or refreshes it when the schema version changes.
// Runs before `next build`, and every night through /api/cron/reset.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { scryptSync } from "node:crypto";
import pg from "pg";

export const VERSION = 7;
export const DEMO_PASSWORD = "demo1234";
const dir = join(process.cwd(), "db");
const read = (f) => readFileSync(join(dir, f), "utf8");

export function hashPassword(password, salt) {
  return `scrypt$${salt}$${scryptSync(password, salt, 32).toString("hex")}`;
}

export async function resetDatabase(url) {
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    const { rows: [who] } = await client.query("SELECT current_user u, current_database() d");
    const id = (s) => client.escapeIdentifier(s);
    await client.query("BEGIN");
    await client.query("SELECT pg_advisory_xact_lock(727272)");
    await client.query("SET LOCAL TIME ZONE 'America/Indiana/Indianapolis'");
    await client.query("DROP SCHEMA IF EXISTS his CASCADE; CREATE SCHEMA his; SET LOCAL search_path = his");
    await client.query(read("tables.sql"));
    await client.query(read("data.sql"));
    await client.query(read("shift.sql"));
    await client.query(read("constraints.sql"));
    await client.query(read("logic.sql"));
    await client.query(read("features.sql"));
    await client.query(read("demo.sql").replaceAll("{{HASH}}", hashPassword(DEMO_PASSWORD, "hospital-demo")));
    await client.query(`CREATE TABLE app_meta (version int NOT NULL, ai_calls int NOT NULL DEFAULT 0, reset_at timestamptz NOT NULL DEFAULT now()); INSERT INTO app_meta (version) VALUES (${VERSION})`);
    await client.query(`ALTER ROLE ${id(who.u)} IN DATABASE ${id(who.d)} SET search_path = his`);
    await client.query(`ALTER ROLE ${id(who.u)} IN DATABASE ${id(who.d)} SET timezone = 'America/Indiana/Indianapolis'`);
    await client.query("COMMIT");
  } catch (e) {
    await client.query("ROLLBACK").catch(() => {});
    throw e;
  } finally {
    await client.end();
  }
}

export async function currentVersion(url) {
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    const { rows: [r] } = await client.query("SELECT to_regclass('his.app_meta') IS NOT NULL ok");
    if (!r.ok) return 0;
    return (await client.query("SELECT version FROM his.app_meta")).rows[0]?.version ?? 0;
  } finally {
    await client.end();
  }
}

if (process.argv[1]?.endsWith("setup.mjs")) {
  const url = process.env.DATABASE_URL_UNPOOLED || process.env.POSTGRES_URL_NON_POOLING || process.env.DATABASE_URL;
  if (!url) {
    console.log("No DATABASE_URL yet. Skipping the database setup.");
  } else if (process.argv.includes("--force") || (await currentVersion(url)) < VERSION) {
    const t = Date.now();
    await resetDatabase(url);
    console.log(`Demo database ready in ${Date.now() - t} ms.`);
  } else {
    console.log("Demo database is up to date.");
  }
}
