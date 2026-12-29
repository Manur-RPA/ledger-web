/* Two people acting at the same moment, on a real database. Runs when TEST_DATABASE_URL points at a local scratch database. */
import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const url = process.env.TEST_DATABASE_URL, local = !!url && ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
describe.skipIf(!local)("two people at once", () => {
  let pool: pg.Pool; beforeAll(() => { pool = new pg.Pool({ connectionString: url, max: 20 }); }); afterAll(() => pool.end());
  async function as<T = unknown>(user: string, sql: string, args: unknown[] = [], pause = 0): Promise<T> {
    const c = await pool.connect();
    try { await c.query("begin"); await c.query("select set_config('role', 'authenticated', true), set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: user, aal: "aal2" })]); const r = await c.query(sql, args); if (pause) await c.query("select pg_sleep($1)", [pause]); await c.query("commit"); return r.rows[0]?.v as T; }
    catch (e) { await c.query("rollback"); throw new Error((e as { detail?: string }).detail ?? String(e)); } finally { c.release(); }
  }
  const user = async () => { const id = randomUUID(); await pool.query("insert into auth.users (id, email, email_confirmed_at) values ($1, $2, now())", [id, `${id}@t.test`]); return id; };
  async function company() { const a = await user(), org = await as<string>(a, "select api.create_organisation($1, 'O') v", [randomUUID()]); return { a, c: await as<string>(a, "select api.create_company($1, $2, 'C', null, null, false, null, '{}', 4, 1) v", [randomUUID(), org]) }; }
  const invite = async (a: string, c: string, u: string, role = "owner") => (await as<{ token: string }>(a, "select api.invite_member($1, $2, $3, $4) v", [randomUUID(), c, `${u}@t.test`, role])).token;
  const accept = (u: string, t: string) => as(u, "select api.accept_invitation($1, $2) v", [randomUUID(), t], 0.02);
  const owners = async (c: string) => Number((await pool.query("select count(*) n from public.company_members where company_id = $1 and role = 'owner'", [c])).rows[0].n);
  const outcome = (r: PromiseSettledResult<unknown>[]) => r.map((x) => (x.status === "fulfilled" ? "ok" : (x.reason as Error).message)).sort();

  it("two owners removing each other always leaves one", async () => {
    for (let i = 0; i < 25; i++) { const { a, c } = await company(), b = await user(); await accept(b, await invite(a, c, b)); const rm = (x: string, y: string) => as(x, "select api.remove_member($1, $2, $3) v", [randomUUID(), c, y], 0.01); expect(outcome(await Promise.allSettled([rm(a, b), rm(b, a)]))).toEqual(["not_found", "ok"]); expect(await owners(c)).toBe(1); }
  });
  it("two owners both stepping down always leaves one", async () => {
    for (let i = 0; i < 25; i++) { const { a, c } = await company(), b = await user(); await accept(b, await invite(a, c, b)); const down = (x: string) => as(x, "select api.change_member_role($1, $2, $3, 'readonly') v", [randomUUID(), c, x], 0.01); expect(outcome(await Promise.allSettled([down(a), down(b)]))).toEqual(["last_owner", "ok"]); expect(await owners(c)).toBe(1); }
  });
  it("one invitation opened twice adds one person", async () => {
    for (let i = 0; i < 15; i++) { const { a, c } = await company(), b = await user(), t = await invite(a, c, b, "readonly"), r = outcome(await Promise.allSettled([accept(b, t), accept(b, t), accept(b, t)])); expect(r.filter((x) => x === "ok")).toHaveLength(1); expect(r.filter((x) => x !== "ok")).toEqual(["invitation_used", "invitation_used"]); }
  });
  it("the same request sent ten times at once creates one record", async () => {
    const a = await user(), key = randomUUID(), r = await Promise.all(Array.from({ length: 10 }, () => as<string>(a, "select api.create_organisation($1, 'Once') v", [key], 0.01))); expect(new Set(r).size).toBe(1); expect((await pool.query("select count(*)::int n from public.organisations where created_by = $1", [a])).rows[0].n).toBe(1);
  });
  it("the organisation limit holds under pressure", async () => {
    const a = await user(), r = outcome(await Promise.allSettled(Array.from({ length: 12 }, () => as(a, "select api.create_organisation($1, 'Many') v", [randomUUID()])))); expect(r.filter((x) => x === "ok")).toHaveLength(5);
  });
  it("two people saving settings cannot overwrite each other", async () => {
    const { a, c } = await company(), save = (n: string) => as(a, "select api.update_company($1, $2, 1, $3, null, null, false, null, '{}', 4, 1, true) v", [randomUUID(), c, n], 0.01); expect(outcome(await Promise.allSettled([save("One"), save("Two")]))).toEqual(["changed_elsewhere", "ok"]);
  });
  it("cancelling and accepting an invitation cannot both succeed", async () => {
    for (let i = 0; i < 15; i++) { const { a, c } = await company(), b = await user(), t = await invite(a, c, b), id = (await pool.query("select id from public.invitations where company_id = $1", [c])).rows[0].id; const r = await Promise.allSettled([accept(b, t), as(a, "select api.revoke_invitation($1, $2) v", [randomUUID(), id])]); expect(r.filter((x) => x.status === "fulfilled")).toHaveLength(1); }
  });
});
