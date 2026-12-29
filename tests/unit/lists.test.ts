/* Lists and attachments with two people at once, on a real database. */
import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const url = process.env.TEST_DATABASE_URL, local = !!url && ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
pg.types.setTypeParser(20, Number); pg.types.setTypeParser(1082, String);

describe.skipIf(!local)("lists and files", () => {
  let pool: pg.Pool; beforeAll(() => { pool = new pg.Pool({ connectionString: url, max: 30 }); }); afterAll(() => pool.end());
  async function rows<T>(user: string, sql: string, args: unknown[] = [], pause = 0): Promise<T[]> {
    const c = await pool.connect();
    try { await c.query("begin"); await c.query("select set_config('role', 'authenticated', true), set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: user, aal: "aal2" })]); const r = await c.query(sql, args); if (pause) await c.query("select pg_sleep($1)", [pause]); await c.query("commit"); return r.rows as T[]; }
    catch (e) { await c.query("rollback"); throw new Error((e as { detail?: string }).detail ?? String(e)); } finally { c.release(); }
  }
  const val = async <T>(u: string, sql: string, args: unknown[] = [], pause = 0) => (await rows<{ v: T }>(u, sql, args, pause))[0]?.v as T;
  const user = async () => { const id = randomUUID(); await pool.query("insert into auth.users (id, email, email_confirmed_at) values ($1, $2, now())", [id, `${id}@t.test`]); return id; };
  const contact = (u: string, c: string, more: object = {}) => val<string>(u, "select api.save_contact($1, $2, null, null, $3) v", [randomUUID(), c, JSON.stringify({ name: "Both", is_customer: true, is_supplier: true, terms_days: 0, ...more })]);
  async function company() {
    const u = await user(), org = await val<string>(u, "select api.create_organisation($1, 'O') v", [randomUUID()]), c = await val<string>(u, "select api.create_company($1, $2, 'C', null, null, true, '123456789', '{}', 4, 1) v", [randomUUID(), org]);
    const acc = Object.fromEntries((await rows<{ code: string; id: string }>(u, "select code, id from public.accounts where company_id = $1", [c])).map((x) => [x.code, x.id])) as Record<string, string>; return { u, c, acc, k: await contact(u, c) };
  }
  type Co = Awaited<ReturnType<typeof company>>; const join = async (o: Co, role: string) => { const b = await user(), { token } = await val<{ token: string }>(o.u, "select api.invite_member($1, $2, $3, $4) v", [randomUUID(), o.c, `${b}@t.test`, role]); await val(b, "select api.accept_invitation($1, $2) v", [randomUUID(), token]); return b; };
  const outcome = (r: PromiseSettledResult<unknown>[]) => r.map((x) => (x.status === "fulfilled" ? "ok" : (x.reason as Error).message)).sort();

  const add = (o: Co, who: string, rec: string, text: string) => val(who, "select api.add_attachment($1, $2, 'contact', $3, 'a.txt', 'text/plain', $4) v", [randomUUID(), o.c, rec, Buffer.from(text).toString("base64")], 0.01);
  it("the same file sent twice at once is kept once", async () => { for (let i = 0; i < 8; i++) { const o = await company(), b = await join(o, "bookkeeper"); expect(outcome(await Promise.allSettled([add(o, o.u, o.k, "x"), add(o, b, o.k, "x")]))).toEqual(["already_exists", "ok"]); } });
  it("a record never gets more than 20 files", async () => { const o = await company(); for (let i = 0; i < 18; i++) await add(o, o.u, o.k, `n${i}`); expect(outcome(await Promise.allSettled(Array.from({ length: 5 }, (_, i) => add(o, o.u, o.k, `m${i}`))))).toEqual(["limit_reached", "limit_reached", "limit_reached", "ok", "ok"]); });
  it("two new defaults at once leave one default", async () => { for (let i = 0; i < 8; i++) { const o = await company(), a = await join(o, "accountant"); const term = (who: string, d: number) => val(who, "select api.save_payment_term($1, $2, null, $3, $4, true, true) v", [randomUUID(), o.c, `${d}`, d], 0.01); expect(outcome(await Promise.allSettled([term(o.u, 60), term(a, 90)]))).toEqual(["ok", "ok"]); expect((await rows<{ n: number }>(o.u, "select count(*) n from public.payment_terms where company_id = $1 and is_default", [o.c]))[0]!.n).toBe(1); } });
  it("the same import pressed twice at once adds each account once", async () => { const o = await company(), a = await join(o, "accountant"), list = JSON.stringify(Array.from({ length: 300 }, (_, i) => ({ path: `Money held:Person ${i}`, subtype: "current_liability" })).concat({ path: "Money held", subtype: "current_liability" })), go = (who: string) => val<{ added: number }>(who, "select api.import_accounts($1, $2, $3, true) v", [randomUUID(), o.c, list]); expect((await Promise.all([go(o.u), go(a)])).map((r) => r.added).sort()).toEqual([0, 301]); });
});
