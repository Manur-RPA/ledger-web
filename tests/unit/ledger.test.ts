/* The ledger under pressure, on a real database, and compared with the reference engine from the tested prototype. */
import { randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

type Line = { account_id: string; debit: number; credit: number };
type Engine = { addDays(d: string, n: number): string; empty(): object; run(s: object, e: object): object; balances(s: object, from: string | null, to: string): Record<string, number>; profitLoss(s: object, from: string | null, to: string): { profit: number }; balanceSheet(s: object, to: string): { thisYear: number; earlier: number; balanced: boolean } };
const B = createRequire(import.meta.url)("../reference/engine.cjs") as Engine;
const url = process.env.TEST_DATABASE_URL, local = !!url && ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
pg.types.setTypeParser(20, Number); pg.types.setTypeParser(1082, String);

describe.skipIf(!local)("ledger", () => {
  let pool: pg.Pool; beforeAll(() => { pool = new pg.Pool({ connectionString: url, max: 25 }); }); afterAll(() => pool.end());
  async function rows<T>(user: string, sql: string, args: unknown[] = [], pause = 0): Promise<T[]> {
    const c = await pool.connect();
    try { await c.query("begin"); await c.query("select set_config('role', 'authenticated', true), set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: user, aal: "aal2" })]); const r = await c.query(sql, args); if (pause) await c.query("select pg_sleep($1)", [pause]); await c.query("commit"); return r.rows as T[]; }
    catch (e) { await c.query("rollback"); throw new Error((e as { detail?: string }).detail ?? String(e)); } finally { c.release(); }
  }
  const val = async <T>(user: string, sql: string, args: unknown[] = [], pause = 0) => (await rows<{ v: T }>(user, sql, args, pause))[0]?.v as T;
  const user = async () => { const id = randomUUID(); await pool.query("insert into auth.users (id, email, email_confirmed_at) values ($1, $2, now())", [id, `${id}@t.test`]); return id; };
  async function company(month = 4, day = 1) {
    const u = await user(), org = await val<string>(u, "select api.create_organisation($1, 'O') v", [randomUUID()]), c = await val<string>(u, "select api.create_company($1, $2, 'C', null, null, false, null, '{}', $3, $4) v", [randomUUID(), org, month, day]);
    const acc = Object.fromEntries((await rows<{ code: string; id: string }>(u, "select code, id from public.accounts where company_id = $1", [c])).map((x) => [x.code, x.id])); return { u, c, acc };
  }
  const join = async (owner: string, c: string, role: string) => { const b = await user(), { token } = await val<{ token: string }>(owner, "select api.invite_member($1, $2, $3, $4) v", [randomUUID(), c, `${b}@t.test`, role]); await val(b, "select api.accept_invitation($1, $2) v", [randomUUID(), token]); return b; };
  const post = (u: string, c: string, date: string, lines: Line[], pause = 0, key: string = randomUUID()) => val<{ status: string; draft_id: string; journal_id: string }>(u, "select api.save_journal_draft($1, $2, null, null, 'manual', $3, 'Test', $4, true) v", [key, c, date, JSON.stringify(lines)], pause);
  const two = (a: Record<string, string>, d: string, c: string, amt: number): Line[] => [{ account_id: a[d]!, debit: amt, credit: 0 }, { account_id: a[c]!, debit: 0, credit: amt }];
  const outcome = (r: PromiseSettledResult<unknown>[]) => r.map((x) => (x.status === "fulfilled" ? "ok" : (x.reason as Error).message)).sort();
  const numbers = async (c: string) => (await pool.query("select number from public.journals where company_id = $1 order by number", [c])).rows.map((x) => x.number as number);

  it("40 journals posted at once get 40 numbers in a row", async () => {
    const { u, c, acc } = await company(); await Promise.all(Array.from({ length: 40 }, (_, i) => post(u, c, "2025-05-05", two(acc, "7100", "1200", i + 1)))); expect(await numbers(c)).toEqual(Array.from({ length: 40 }, (_, i) => i + 1));
  });
  it("the same request sent eight times at once posts once", async () => {
    const { u, c, acc } = await company(), key = randomUUID(), r = await Promise.all(Array.from({ length: 8 }, () => post(u, c, "2025-05-05", two(acc, "7100", "1200", 5), 0.01, key))); expect(new Set(r.map((x) => x.journal_id)).size).toBe(1); expect(await numbers(c)).toEqual([1]);
  });
  it("nothing slips into a period while it is being locked", async () => {
    for (let i = 0; i < 12; i++) { const { u, c, acc } = await company(); const lock = val(u, "select api.set_period_status($1, $2, '2025-05-01', 'locked', null) v", [randomUUID(), c], 0.01); const r = await Promise.allSettled([lock, ...Array.from({ length: 4 }, () => post(u, c, "2025-05-05", two(acc, "7100", "1200", 5), 0.005))]); expect(r[0]!.status).toBe("fulfilled"); const ok = r.slice(1).filter((x) => x.status === "fulfilled").length; expect(new Set(outcome(r.slice(1)).filter((x) => x !== "ok"))).toEqual(new Set(ok < 4 ? ["period_locked"] : [])); const late = await pool.query("select count(*)::int n from public.journals j join public.audit_log a on a.entity = 'accounting_periods' and a.company_id = j.company_id and a.new_values ->> 'status' = 'locked' where j.company_id = $1 and j.posted_at > a.occurred_at", [c]); expect(late.rows[0].n).toBe(0); }
  });
  it("nobody can add lines to a journal posted earlier, even with full database rights", async () => {
    const { u, c, acc } = await company(), { journal_id: j } = await post(u, c, "2025-05-05", two(acc, "7100", "1200", 5));
    await expect(pool.query("insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) values ($1, $2, 3, '2025-05-05', $3, 5, 0), ($1, $2, 4, '2025-05-05', $4, 0, 5)", [c, j, acc["7100"], acc["1200"]])).rejects.toThrow("Lines cannot be added to a posted journal.");
  });
  it("two approvers at once post one journal", async () => {
    const { u, c, acc } = await company(), a = await join(u, c, "accountant"), b = await join(u, c, "accountant"); await val(u, "select api.set_journal_approval_limit($1, $2, 1, 0) v", [randomUUID(), c]);
    for (let i = 1; i <= 10; i++) { const d = await post(u, c, "2025-05-05", two(acc, "7100", "1200", 5)); expect(d.status).toBe("submitted"); const ok = (x: string) => val(x, "select api.approve_journal_draft($1, $2, 2) v", [randomUUID(), d.draft_id], 0.01); expect(outcome(await Promise.allSettled([ok(a), ok(b)]))).toEqual(["changed_elsewhere", "ok"]); expect(await numbers(c)).toHaveLength(i); }
  });
  it("approving and rejecting at once does one of them", async () => {
    const { u, c, acc } = await company(), a = await join(u, c, "accountant"), b = await join(u, c, "accountant"); await val(u, "select api.set_journal_approval_limit($1, $2, 1, 0) v", [randomUUID(), c]);
    for (let i = 0; i < 10; i++) { const d = await post(u, c, "2025-05-05", two(acc, "7100", "1200", 5)), r = await Promise.allSettled([val(a, "select api.approve_journal_draft($1, $2, 2) v", [randomUUID(), d.draft_id]), val(b, "select api.reject_journal_draft($1, $2, 2, 'no') v", [randomUUID(), d.draft_id])]); expect(r.filter((x) => x.status === "fulfilled")).toHaveLength(1); }
  });
  it("one journal can't be reversed twice", async () => {
    const { u, c, acc } = await company(); for (let i = 0; i < 10; i++) { const { journal_id: j } = await post(u, c, "2025-05-05", two(acc, "7100", "1200", 5)), rev = () => val(u, "select api.reverse_journal($1, $2, $3, '2025-05-05', 'x') v", [randomUUID(), c, j], 0.01); expect(outcome(await Promise.allSettled([rev(), rev(), rev()]))).toEqual(["already_reversed", "already_reversed", "ok"]); }
  });
  it("an account can't be deleted or switched off while someone posts to it", async () => {
    for (let i = 0; i < 10; i++) { const { u, c, acc } = await company(), kill = i % 2 ? val(u, "select api.delete_account($1, $2, $3) v", [randomUUID(), c, acc["7100"]]) : val(u, "select api.update_account($1, $2, $3, '7100', 'x', 'operating_expense', null, 'none', false) v", [randomUUID(), c, acc["7100"]]); const r = await Promise.allSettled([post(u, c, "2025-05-05", two(acc, "7100", "1200", 5), 0.005), kill]), n = (await numbers(c)).length; expect(n).toBe(r[0]!.status === "fulfilled" ? 1 : 0); if (i % 2) expect(r.filter((x) => x.status === "fulfilled")).toHaveLength(1); }
  });
  it("opening balances entered twice at once are saved once", async () => {
    for (let i = 0; i < 8; i++) { const { u, c, acc } = await company(), open = () => val(u, "select api.save_journal_draft($1, $2, null, null, 'opening', '2025-03-31', null, $3, true) v", [randomUUID(), c, JSON.stringify(two(acc, "1200", "3000", 500))], 0.01); expect(outcome(await Promise.allSettled([open(), open()]))).toEqual(["already_posted", "ok"]); }
  });

  it.each([[1, 1], [4, 1], [4, 6]])("matches the reference engine to the penny over four years (year starts %i/%i)", async (month, day) => {
    const { u, c, acc } = await company(month, day), at = "2026-01-01T00:00:00Z", codes = ["0030", "1200", "1999", "2300", "3200", "4000", "4010", "4900", "5000", "7100", "7500", "7900"]; let seed = month * 31 + day; const R = (n: number) => { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; };
    let n = 0, s = B.run(B.empty(), { id: "0", type: "company.create", by: "a", at, seq: 1, p: { name: "C", yearStart: `${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}` } }); const ref = (k: string) => ({ "1999": "a1103", "2300": "a2230", "3200": "a3200", "9000": "a7910" })[k] ?? `a${k}`, journals: { id: string; date: string; no: number }[] = [];
    for (let i = 0; i < 160; i++) {
      const date = B.addDays("2022-04-01", R(1460));
      if (i % 9 === 8) { const j = journals[R(journals.length)]!, d = B.addDays(j.date, R(300)), r = await Promise.allSettled([val(u, "select api.reverse_journal($1, $2, $3, $4, 'x') v", [randomUUID(), c, j.id, d])]); let ok = true; try { s = B.run(s, { id: `r${i}`, type: "journal.reverse", by: "a", at, p: { no: j.no, date: d } }); n++; } catch { ok = false; } expect(r[0]!.status === "fulfilled", `reversal ${i}`).toBe(ok); continue; }
      const k = 1 + R(4), amts = Array.from({ length: k }, () => 1 + R(5_000_000)), sum = amts.reduce((a, b) => a + b, 0), one = codes[R(codes.length)]!, others = amts.map(() => codes[R(codes.length)]!), flip = R(2) === 1, mk = (code: string, amt: number, dr: boolean) => ({ code, dr: dr ? amt : 0, cr: dr ? 0 : amt }), ls = [mk(one, sum, flip), ...others.map((o, x) => mk(o, amts[x]!, !flip))];
      const r = await post(u, c, date, ls.map((l) => ({ account_id: acc[l.code]!, debit: l.dr, credit: l.cr }))); s = B.run(s, { id: `j${i}`, type: "journal.post", by: "a", at, p: { date, desc: "x", lines: ls.map((l) => ({ acc: ref(l.code), dr: l.dr, cr: l.cr })) } }); journals.push({ id: r.journal_id, date, no: ++n });
    }
    for (let i = 0; i < 60; i++) {
      const to = B.addDays("2022-03-25", R(1700)), tb = await rows<{ code: string; type: string; debit: number; credit: number }>(u, "select code, type, debit, credit from api.trial_balance($1, $2)", [c, to]), got = Object.fromEntries(tb.map((x) => [x.code, x.debit - x.credit])), all = B.balances(s, null, to), bs = B.balanceSheet(s, to), pl = (t: string) => t === "income" || t === "expense";
      expect(tb.reduce((a, x) => a + x.debit - x.credit, 0)).toBe(0); expect(bs.balanced).toBe(true); for (const k of codes.filter((k) => k < "4000")) expect(got[k] ?? 0, `${k} on ${to}`).toBe(all[ref(k)] ?? 0); expect(-tb.filter((x) => pl(x.type)).reduce((a, x) => a + x.debit - x.credit, 0) || 0, `profit on ${to}`).toBe(bs.thisYear || 0); expect(-(got["3100"] ?? 0) || 0, `retained earnings on ${to}`).toBe(bs.earlier || 0);
      const from = B.addDays(to, -R(700)), gl = await rows<{ code: string; account_id: string; opening: number; debits: number; credits: number; year_end: number; closing: number }>(u, "select * from api.general_ledger($1, $2, $3)", [c, from, to]); expect(gl.reduce((a, x) => a + x.year_end, 0)).toBe(0); expect(gl.reduce((a, x) => a + x.debits - x.credits, 0)).toBe(0);
      for (const g of gl) { expect(g.closing, `${g.code} closes at the trial balance`).toBe(got[g.code] ?? 0); if (i % 6 === 0) { const l = await rows<{ balance: number }>(u, "select balance from api.account_ledger($1, $2, $3, $4, 0, 500)", [c, g.account_id, from, to]); expect(l.at(-1)?.balance ?? g.opening, `${g.code} ledger ends at the trial balance`).toBe(g.closing); } }
    }
  }, 120_000);

  it("stays quick with 20,000 journals", async () => {
    const { u, c, acc } = await company(); await post(u, c, "2025-05-05", two(acc, "7100", "1200", 5)); const p = await pool.connect();
    try { await p.query("begin"); await p.query("set local session_replication_role = replica"); await p.query(`with x as (select g, gen_random_uuid() id, (date '2024-04-01' + (g % 600)) d from generate_series(2, 20000) g), per as (select x.*, (private.ensure_period($1, d)).id pid from x), ins as (insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, created_by, posted_by, request_key) select id, $1, g, d, pid, 'manual', id, 'Bulk ' || g, 100, $2, $2, id from per returning id, journal_date) select count(*) from ins`, [c, u]); await p.query("insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) select $1, j.id, n, j.journal_date, case n when 1 then $2::uuid else $3::uuid end, case n when 1 then 100 else 0 end, case n when 1 then 0 else 100 end from public.journals j, generate_series(1, 2) n where j.company_id = $1 and j.number > 1", [c, acc["7100"], acc["1200"]]); await p.query("update private.number_sequences set last = 20000 where company_id = $1", [c]); await p.query("commit"); await p.query("analyze"); } finally { p.release(); }
    const time = async (n: string, f: () => Promise<unknown>) => { const t = performance.now(); await f(); const ms = Math.round(performance.now() - t); console.error(`  ${n}: ${ms} ms`); expect(ms, n).toBeLessThan(1500); };
    await time("post a journal", () => post(u, c, "2025-05-05", two(acc, "7100", "1200", 5))); await time("trial balance", () => rows(u, "select * from api.trial_balance($1, '2025-12-31')", [c])); await time("general ledger", () => rows(u, "select * from api.general_ledger($1, '2025-04-01', '2025-12-31')", [c])); await time("account ledger page", () => rows(u, "select * from api.account_ledger($1, $2, '2024-04-01', '2025-12-31', 15000, 100)", [c, acc["1200"]])); await time("journal search", () => rows(u, "select * from api.list_journals($1, 'Bulk 777')", [c]));
  }, 120_000);
});
