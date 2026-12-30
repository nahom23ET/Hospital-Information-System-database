import "server-only";
import pg from "pg";
import { attachDatabasePool } from "@vercel/functions";

// Dates stay as plain strings in hospital time, so nothing shifts between time zones.
pg.types.setTypeParser(1082, (v) => v);
pg.types.setTypeParser(1114, (v) => v);
pg.types.setTypeParser(1700, Number);
pg.types.setTypeParser(20, Number);

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Row = Record<string, any>;

const store = globalThis as unknown as { __pool?: pg.Pool };

export function pool() {
  if (!store.__pool) {
    const url = process.env.DATABASE_URL;
    if (!url) throw new Error("DATABASE_URL is not set");
    store.__pool = new pg.Pool({ connectionString: url, max: 8 });
    attachDatabasePool(store.__pool);
  }
  return store.__pool;
}

export async function q<T extends Row = Row>(text: string, params: unknown[] = []): Promise<T[]> {
  return (await pool().query(text, params)).rows as T[];
}

export async function one<T extends Row = Row>(text: string, params: unknown[] = []): Promise<T | undefined> {
  return (await q<T>(text, params))[0];
}

/** Who is acting: a staff user, a portal account, or a visitor who is not signed in. */
export type Actor = { user: number } | { account: number } | "visitor";
/** Runs the work in one transaction and tells the audit log who is acting. */
export async function tx<T>(actor: Actor, work: (c: pg.PoolClient) => Promise<T>): Promise<T> {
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
