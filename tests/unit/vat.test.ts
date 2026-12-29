/* VAT returns under pressure, on a real database: two people at once, and a large company. */
import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const url = process.env.TEST_DATABASE_URL, local = !!url && ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
pg.types.setTypeParser(20, Number); pg.types.setTypeParser(1082, String);

describe.skipIf(!local)("VAT returns", () => {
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
  const save = (o: Co, type: string, date: string, lines: object[], more: object = {}, pause = 0, key: string = randomUUID(), who = o.u) => val<{ status: string; document_id: string }>(who, "select api.save_document($1, $2, null, null, $3, $4, true) v", [key, o.c, type, JSON.stringify({ contact_id: o.k, doc_date: date, lines, ...more })], pause).then((x) => x.document_id);
  const outcome = (r: PromiseSettledResult<unknown>[]) => r.map((x) => (x.status === "fulfilled" ? "ok" : (x.reason as Error).message)).sort();

  const open = (o: Co, start = "2025-04-01", end = "2025-06-30") => val<string>(o.u, "select api.create_vat_return($1, $2, $3, $4) v", [randomUUID(), o.c, start, end]);
  const step = (o: Co, what: string, r: string, version: number, who = o.u, pause = 0) => val(who, `select api.${what}_vat_return($1, $2, $3, $4) v`, [randomUUID(), o.c, r, version], pause);
  const figures = (o: Co, r: string) => val<{ unchanged: boolean; boxes: number[] }>(o.u, "select api.vat_return_figures($1, $2) v", [o.c, r]);
  const standard = (o: Co) => [{ description: "x", quantity: "1", unit_price: 1000, account_id: o.acc["4000"], vat_code: "standard" }];
  const ready = async () => { const o = await company(), a = await join(o, "accountant"), b = await join(o, "accountant"); await save(o, "invoice", "2025-05-05", standard(o)); const r = await open(o); await step(o, "prepare", r, 1); return { o, a, b, r }; };

  it("nothing slips into a return while it is being approved", async () => {
    let kept = 0, stopped = 0;
    for (let i = 0; i < 16; i++) {
      const { o, a, r } = await ready(), sale = () => save(o, "invoice", "2025-05-05", standard(o), {}, 0.01), before = i % 2 ? [sale(), sale()] : []; if (i % 2) await new Promise((x) => setTimeout(x, 15));
      const all = await Promise.allSettled([step(o, "approve", r, 2, a, 0.01), sale(), sale(), ...before]), f = await figures(o, r);
      if (all[0]!.status === "fulfilled") { expect(f.unchanged).toBe(true); expect(f.boxes[0]).toBe(200); expect(outcome(all.slice(1))).toEqual(all.slice(1).map(() => "vat_period_closed")); kept++; } else { expect((all[0] as PromiseRejectedResult).reason.message).toBe("changed_since"); expect(f.boxes[0]).toBeGreaterThan(200); stopped++; }
    }
    expect(kept).toBeGreaterThan(0); expect(stopped).toBeGreaterThan(0);
  });
  it("two approvers at once approve once", async () => { for (let i = 0; i < 10; i++) { const { o, a, b, r } = await ready(); expect(outcome(await Promise.allSettled([step(o, "approve", r, 2, a, 0.01), step(o, "approve", r, 2, b, 0.01)]))).toEqual(["changed_elsewhere", "ok"]); } });
  it("approving and reopening at once does one of them", async () => { for (let i = 0; i < 10; i++) { const { o, a, b, r } = await ready(); expect(outcome(await Promise.allSettled([step(o, "approve", r, 2, a), step(o, "reopen", r, 2, b)]))).toEqual(["changed_elsewhere", "ok"]); } });
  it("the same period started twice at once is started once", async () => { for (let i = 0; i < 10; i++) { const o = await company(); expect(outcome(await Promise.allSettled([open(o), open(o)]))).toEqual(["invalid_input", "ok"]); } });
  it("relief on one invoice can't be claimed twice at once", async () => {
    for (let i = 0; i < 8; i++) {
      const o = await company(), d = await save(o, "invoice", "2025-04-05", standard(o), { due_date: "2025-04-05" }), a = await join(o, "accountant"), r = await open(o); await step(o, "prepare", r, 1); await step(o, "approve", r, 2, a); await val(o.u, "select api.write_off($1, $2, $3, '2025-07-01', 1200, 'x') v", [randomUUID(), o.c, d]);
      const claim = () => val(o.u, "select api.add_vat_adjustment($1, $2, 'bad_debt_relief', 4, 200, '2025-11-01', $3, $4, null, null, 'x') v", [randomUUID(), o.c, o.acc["8110"], d], 0.01); expect(outcome(await Promise.allSettled([claim(), claim()]))).toEqual(["invalid_input", "ok"]);
    }
  });
  it("a month can't be unlocked while its return is approved", async () => { for (let i = 0; i < 8; i++) { const { o, a, r } = await ready(); await val(o.u, "select api.set_period_status($1, $2, '2025-05-01', 'locked', null) v", [randomUUID(), o.c]); const got = await Promise.allSettled([step(o, "approve", r, 2, a, 0.01), val(o.u, "select api.set_period_status($1, $2, '2025-05-01', 'open', 'x') v", [randomUUID(), o.c], 0.01)]); expect(got[0]!.status).toBe("fulfilled"); expect(["ok,ok", "ok,vat_period_closed"]).toContain(outcome(got).join()); } });

  it("stays quick with 60,000 journals", async () => {
    const o = await company(); await save(o, "invoice", "2025-04-02", standard(o)); const p = await pool.connect();
    try {
      await p.query("begin"); await p.query("set local session_replication_role = replica");
      await p.query("create temp table g on commit drop as select g, gen_random_uuid() j, date '2025-04-01' + (g % 360) t from generate_series(2, 60000) g");
      await p.query("insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, created_by, posted_by, request_key) select g.j, j.company_id, g.g, g.t, j.period_id, j.source_type, gen_random_uuid(), 'x', j.total, j.created_by, j.created_by, gen_random_uuid() from g, public.journals j where j.company_id = $1", [o.c]);
      await p.query("insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit, description, contact_id, tax_point, vat_code, vat_side, vat_net, vat_amount) select l.company_id, g.j, l.line_no, g.t, l.account_id, l.debit, l.credit, l.description, l.contact_id, case when l.vat_code is not null then g.t end, l.vat_code, l.vat_side, l.vat_net, l.vat_amount from g, public.journal_lines l where l.company_id = $1", [o.c]);
      await p.query("commit"); await p.query("analyze public.journals"); await p.query("analyze public.journal_lines");
    } finally { p.release(); }
    const r = await open(o), slow: string[] = [];
    const time = async (name: string, limit: number, f: () => Promise<unknown>) => { const t = performance.now(); await f(); const ms = Math.round(performance.now() - t); if (ms > limit) slow.push(`${name} ${ms} ms`); };
    await time("VAT figures", 1500, () => figures(o, r)); await time("VAT entries", 1500, () => rows(o.u, "select * from api.vat_return_entries($1, $2)", [o.c, r])); await time("profit and loss", 1500, () => val(o.u, "select api.profit_and_loss($1, '2025-04-01', '2026-03-31', '2024-04-01', '2025-03-31') v", [o.c]));
    await time("balance sheet", 1500, () => val(o.u, "select api.balance_sheet($1, '2026-03-31', '2025-03-31') v", [o.c])); await time("customer statement", 1500, () => rows(o.u, "select * from api.contact_statement($1, $2, 'sales', '2025-04-01', '2025-04-30')", [o.c, o.k])); await time("VAT account", 1500, () => rows(o.u, "select * from api.vat_account($1)", [o.c]));
    await time("export of 5,000 journals", 3000, () => rows(o.u, "select * from api.export_lines($1, '2025-04-01', '2026-03-31')", [o.c])); await time("checks of the books", 8000, () => rows(o.u, "select * from api.check_books($1)", [o.c])); await time("prepare", 4000, () => step(o, "prepare", r, 1)); expect(slow).toEqual([]);
  }, 180_000);
});
