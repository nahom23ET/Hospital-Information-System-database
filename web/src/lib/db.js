import "server-only";
import pg from "pg";
import { attachDatabasePool } from "@vercel/functions";

// Dates stay as plain strings in hospital time, so nothing shifts between time zones.
pg.types.setTypeParser(1082, (v) => v);
pg.types.setTypeParser(1114, (v) => v);
pg.types.setTypeParser(1700, Number);
pg.types.setTypeParser(20, Number);

const store = globalThis;

export function pool() {
  if (!store.__pool) {
    const url = process.env.DATABASE_URL;
    if (!url) throw new Error("DATABASE_URL is not set");
    store.__pool = new pg.Pool({ connectionString: url, max: 8 });
    attachDatabasePool(store.__pool);
  }
  return store.__pool;
}

export async function q(text, params = []) {
  return (await pool().query(text, params)).rows;
}

export async function one(text, params = []) {
  return (await q(text, params))[0];
}

/**
 * Runs the work in one transaction and tells the audit log who is acting.
 * `actor` is `{ user }` for staff, `{ account }` for the portal, or "visitor" for someone who is not signed in.
 */
export async function tx(actor, work) {
  const c = await pool().connect();
  try {
    await c.query("BEGIN");
    await c.query("SELECT set_config('app.user_id', $1, true), set_config('app.account_id', $2, true), set_config('app.visitor', $3, true)",
      actor === "visitor" ? ["", "", "1"] : "user" in actor ? [String(actor.user), "", ""] : ["", String(actor.account), ""]);
    const out = await work(c);
    await c.query("COMMIT");
    return out;
  } catch (e) {
    await c.query("ROLLBACK").catch(() => {});
    throw e;
  } finally {
    c.release();
  }
}
