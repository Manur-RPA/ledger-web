/* Quotes, repeating entries and bank rules with two people at once, and with many lines, on a real database. */
import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const url = process.env.TEST_DATABASE_URL, local = !!url && ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
pg.types.setTypeParser(20, Number); pg.types.setTypeParser(1082, String);

describe.skipIf(!local)("quotes, repeating entries and bank rules", () => {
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

  const day = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString().slice(0, 10), J = JSON.stringify;
  const details = (o: Co) => ({ contact_id: o.k, doc_date: day(-40), lines: [{ description: "Work {month}", quantity: "1", unit_price: 10000, account_id: o.acc["4000"], vat_code: "standard" }] });
  const count = async (sql: string, args: unknown[]) => (await pool.query(`select count(*)::int n from ${sql}`, args)).rows[0].n as number;

  it("two people making the drafts at once make each date once", async () => {
    for (let i = 0; i < 6; i++) {
      const o = await company(), b = await join(o, "bookkeeper"); await val(o.u, "select api.save_repeat($1, $2, null, null, 'invoice', 'Weekly', $3, $4) v", [randomUUID(), o.c, J(details(o)), J({ every: 1, unit: "week", next_date: day(-21) })]);
      const made = await Promise.all([o.u, b, o.u].map((u) => val<{ made: number }>(u, "select api.run_repeats($1, $2) v", [randomUUID(), o.c], 0.01))); expect(made.map((x) => x.made).sort()).toEqual([0, 0, 4]); expect(await count("public.documents where company_id = $1", [o.c])).toBe(4);
    }
  });
  it("a dropped connection and a second press make nothing extra", async () => {
    const o = await company(), key = randomUUID(); await val(o.u, "select api.save_repeat($1, $2, null, null, 'invoice', 'Weekly', $3, $4) v", [randomUUID(), o.c, J(details(o)), J({ every: 1, unit: "week", next_date: day(-7) })]);
    const go = () => val(o.u, "select api.run_repeats($1, $2) v", [key, o.c]), first = await go(); expect(await go()).toEqual(first); expect(await count("public.documents where company_id = $1", [o.c])).toBe(2);
  });
  it("a long gap is caught up 100 at a time, with no date missed or repeated", async () => {
    const o = await company(); for (let i = 0; i < 3; i++) await val(o.u, "select api.save_repeat($1, $2, null, null, 'invoice', 'Weekly', $3, $4) v", [randomUUID(), o.c, J(details(o)), J({ every: 1, unit: "week", next_date: day(-350) })]);
    const run = () => val<{ made: number; more: boolean }>(o.u, "select api.run_repeats($1, $2) v", [randomUUID(), o.c]); expect(await run()).toMatchObject({ made: 100, more: true }); expect(await run()).toMatchObject({ made: 53, more: false });
    expect(await count("(select doc_date from public.documents where company_id = $1 group by 1 having count(*) = 3) x", [o.c])).toBe(51);
  });
  it("one quote never becomes two invoices", async () => {
    for (let i = 0; i < 6; i++) {
      const o = await company(), b = await join(o, "bookkeeper"), q = await val<string>(o.u, "select api.save_quote($1, $2, null, null, $3, true) v", [randomUUID(), o.c, J(details(o))]);
      expect(outcome(await Promise.allSettled([o.u, b].map((u) => val(u, "select api.quote_to_invoice($1, $2, 2, $3) v", [randomUUID(), q, day(0)], 0.01))))).toEqual(["changed_elsewhere", "ok"]); expect(await count("public.documents where company_id = $1", [o.c])).toBe(1);
    }
  });
  it("two people applying rules to 1,500 lines with 200 rules code each line once, and quickly", async () => {
    const o = await company(), b = await join(o, "bookkeeper"), rule = (text: string, account: string) => val(o.u, "select api.save_bank_rule($1, $2, null, null, $3) v", [randomUUID(), o.c, J({ name: text, direction: "out", match_how: "contains", match_text: text, account_id: o.acc[account], vat_code: "standard" })]);
    for (let i = 0; i < 199; i++) await rule(`shop ${1000 + i}`, "7100"); await rule("shop", "7200");
    const lines = Array.from({ length: 1500 }, (_, i) => ({ date: day(-30 + (i % 25)), description: `CARD SHOP ${1000 + (i % 250)} REF ${i}`, amount: -(1000 + i) })); await val(o.u, "select api.import_bank_statement($1, $2, $3, 'x.csv', $4, $5) v", [randomUUID(), o.c, o.acc["1200"], "a".repeat(64), J(lines)]);
    let done = 0, slowest = 0; for (let i = 0; i < 3; i++) { const t = performance.now(), r = await Promise.all([o.u, b].map((u) => val<{ done: number }>(u, "select api.apply_bank_rules($1, $2, $3, false) v", [randomUUID(), o.c, o.acc["1200"]]))); slowest = Math.max(slowest, performance.now() - t); done += r[0]!.done + r[1]!.done; }
    expect(done).toBe(1500); expect(await count("public.bank_lines where company_id = $1 and status = 'review'", [o.c])).toBe(0); expect(slowest).toBeLessThan(8000);
    const sum = (await pool.query("select a.code, sum(l.debit - l.credit)::bigint s from public.journal_lines l join public.accounts a on a.id = l.account_id where l.company_id = $1 group by 1", [o.c])).rows as { code: string; s: number }[], of = (c: string) => sum.find((x) => x.code === c)?.s ?? 0;
    expect(of("1200")).toBe(lines.reduce((t, l) => t + l.amount, 0)); expect(sum.reduce((t, x) => t + x.s, 0)).toBe(0); const net = (l: { amount: number }) => -l.amount - Math.round(-l.amount / 6); expect(of("7200")).toBe(lines.filter((_, i) => i % 250 >= 199).reduce((t, l) => t + net(l), 0)); expect(of("7100")).toBe(lines.filter((_, i) => i % 250 < 199).reduce((t, l) => t + net(l), 0));
  }, 60_000);
});
