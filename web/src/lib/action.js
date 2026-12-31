import "server-only";
import { refresh } from "next/cache";
import { redirect } from "next/navigation";
import { getSession } from "./auth";
import { tx } from "./db";
import { getT } from "./i18n";

export class Problem extends Error {}

/** Reads and checks form fields. A missing field is a message for the person, not a crash. */
export class Form {
  constructor(fd) { this.fd = fd; }
  text(name, label = name, max = 4000) {
    const v = this.opt(name, max);
    if (!v) throw new Problem(`Fill in: ${label}`);
    return v;
  }
  opt(name, max = 4000) {
    const v = String(this.fd.get(name) ?? "").trim();
    if (v.length > max) throw new Problem(`Keep this under ${max} characters`);
    return v || null;
  }
  id(name, label = name) {
    const v = this.optId(name);
    if (v === null) throw new Problem(`Choose: ${label}`);
    return v;
  }
  optId(name) {
    const v = this.opt(name);
    if (v === null) return null;
    if (!/^\d{1,9}$/.test(v)) throw new Problem("That choice is not valid");
    return Number(v);
  }
  num(name, label, min, max) {
    const v = this.optNum(name, label, min, max);
    if (v === null) throw new Problem(`Fill in: ${label}`);
    return v;
  }
  optNum(name, label, min, max) {
    const raw = this.opt(name);
    if (raw === null) return null;
    const v = Number(raw);
    if (!Number.isFinite(v) || v < min || v > max) throw new Problem(`${label} must be between ${min} and ${max}`);
    return v;
  }
  pick(name, options, label = name) {
    const v = this.opt(name);
    if (!options.includes(v)) throw new Problem(`Choose: ${label}`);
    return v;
  }
  date(name, label = name) {
    const v = this.optDate(name);
    if (!v) throw new Problem(`Fill in: ${label}`);
    return v;
  }
  optDate(name) {
    const v = this.opt(name);
    if (v === null) return null;
    if (!/^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2})?$/.test(v) || Number.isNaN(Date.parse(v))) throw new Problem("Enter a valid date");
    return v.replace("T", " ");
  }
  has(name) {
    return this.fd.get(name) === "on";
  }
}

const wrap = (c) => ({
  q: async (s, p = []) => (await c.query(s, p)).rows,
  one: async (s, p = []) => (await c.query(s, p)).rows[0],
});

function explain(e) {
  if (e instanceof Problem) return e.message;
  const code = e.code;
  if (code === "P0001") return e.message; // a rule written in the database
  if (code === "23505") return "This already exists";
  if (code === "23514" || code === "23502") return "Some of these details are not allowed together. Check the form";
  if (code === "23503") return "One of the choices no longer exists. Reload the page";
  if (code === "22001") return "One of the fields is too long";
  console.error(e);
  return "Something went wrong. Nothing was saved";
}

async function perform(actor, work) {
  let out;
  try {
    out = await tx(actor, (c) => work(wrap(c)));
  } catch (e) {
    return { error: explain(e), at: Date.now() };
  }
  if (typeof out !== "string") redirect(out.go);
  refresh();
  return { ok: out, at: Date.now() };
}

/** Every staff change goes through here: it checks the permission again on the server. */
export async function staffAction(perm, fd, work) {
  const me = await getSession();
  if (!me) return { error: "You were signed out. Sign in again", at: Date.now() };
  if (me.kind !== "staff" || !me.perms.has(perm)) return { error: "Your role can't do this", at: Date.now() };
  return perform({ user: me.userId }, (db) => work(db, new Form(fd), me));
}

/**
 * Every patient change goes through here. The patient id always comes from the sign-in, never from the form.
 * The form does say whose record was on screen. If the caregiver switched in another tab since then, nothing is saved.
 */
export async function patientAction(fd, work) {
  const me = await getSession();
  if (!me || me.kind !== "patient") return { error: "You were signed out. Sign in again", at: Date.now() };
  if (fd.get("record") !== String(me.patientId)) return { error: (await getT()).t("You switched to another person's record in another window. Reload this page and try again."), at: Date.now() };
  return perform({ account: me.accountId }, (db) => work(db, new Form(fd), me));
}

/** For the few forms on the public site, where nobody is signed in. */
export async function publicAction(fd, work) {
  return perform("visitor", (db) => work(db, new Form(fd)));
}

export function needProvider(me) {
  if (!me.providerId) throw new Problem("Only a doctor or other provider can do this");
  return me.providerId;
}
