"use server";
import { createHash, randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { MAX_ROWS, parseCsv, readStatement } from "@/lib/csv";
import { dbFailure, type Result } from "@/lib/errors";
import { parsePence, parseSigned } from "@/lib/money";
import { dateSchema, keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; }, no = (error: string): Result => ({ ok: false, error }), bad = (e: z.ZodError): Result => no(e.issues[0]?.message ?? "Check what you entered.");
const id = z.uuid("Reload the page and try again."), reason = z.string().trim().min(1, "A reason is required.").max(200, "The reason is too long (maximum 200 characters).");
const fields = <T extends z.ZodRawShape>(f: FormData, shape: T) => z.object({ key: keySchema, company: id, ...shape }).safeParse(Object.fromEntries(["key", "company", ...Object.keys(shape)].map((k) => [k, str(f, k)])));
async function run(company: string, fn: string, args: Record<string, unknown>, message: string, to?: string): Promise<Result> { const { error } = await (await supabase()).schema("api").rpc(fn, args); if (error) return dbFailure(error); revalidatePath(`/c/${company}`, "layout"); if (to) redirect(`/c/${company}/${to}`); return { ok: true, message }; }

const applied = z.object({ done: z.number(), held: z.number(), left: z.number(), problems: z.array(z.object({ description: z.string(), note: z.string() })) });
const column = z.number().int().min(0).max(200), mapping = z.object({ header: z.number().int().min(-1).max(100), order: z.enum(["dmy", "mdy", "ymd"]), date: column, description: z.array(column).min(1, "Choose the description column.").max(4), amount: column.nullable(), in: column.nullable(), out: column.nullable(), balance: column.nullable(), flip: z.boolean() });
/** Reads the file again on the server, so what is saved never depends on the preview. The file itself isn't kept. */
export async function importStatement(f: FormData): Promise<Result> {
  const p = fields(f, { account: id, file: z.string().trim().min(1).max(200) }); if (!p.success) return bad(p.error); const text = str(f, "text"); if (!text || text.length > 2_000_000) return no("The file is empty or larger than 2 MB. Export a shorter date range.");
  let raw: unknown; try { raw = JSON.parse(str(f, "mapping")); } catch { return no("Choose the file again."); } const m = mapping.safeParse(raw); if (!m.success) return bad(m.error); if (m.data.amount === null && (m.data.in === null || m.data.out === null)) return no("Choose the amount column, or both the money in and money out columns.");
  const s = readStatement(parseCsv(text), m.data); if (s.problems.length) return no(`${s.problems.length} ${s.problems.length === 1 ? "row" : "rows"} can't be read. ${s.problems[0]}`); if (!s.rows.length) return no("No rows were found in this file."); if (s.rows.length > MAX_ROWS) return no("The file has more than 5,000 rows. Export a shorter date range.");
  const { data, error } = await (await supabase()).schema("api").rpc("import_bank_statement", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_file_name: p.data.file, p_file_hash: createHash("sha256").update(text).digest("hex"), p_rows: s.rows }); if (error) return dbFailure(error);
  const r = z.object({ added: z.number(), skipped: z.number(), duplicates: z.number(), balances_follow: z.boolean().nullable() }).parse(data);
  /* Rules marked for it run straight away. If they can't, the statement is still saved. */
  const rules = await (await supabase()).schema("api").rpc("apply_bank_rules", { p_key: randomUUID(), p_company: p.data.company, p_account: p.data.account, p_import: true }), ran = applied.safeParse(rules.data); revalidatePath(`/c/${p.data.company}`, "layout"); redirect(`/c/${p.data.company}/bank/${p.data.account}?${new URLSearchParams({ added: String(r.added), skipped: String(r.skipped), duplicates: String(r.duplicates), ...(r.balances_follow === false ? { broken: "1" } : {}), ...(rules.error || !ran.success ? { rules: "failed" } : ran.data.done ? { coded: String(ran.data.done) } : {}) })}`);
}
export async function removeImport(f: FormData): Promise<Result> { const p = fields(f, { import: id, reason }); if (!p.success) return bad(p.error); return run(p.data.company, "remove_bank_import", { p_key: p.data.key, p_company: p.data.company, p_import: p.data.import, p_reason: p.data.reason }, "Removed."); }

const many = (f: FormData, k: string) => z.array(id).max(200).safeParse(f.getAll(k));
export async function matchLines(f: FormData): Promise<Result> {
  const p = fields(f, { account: id, line: id }), lines = many(f, "other"), entries = z.array(z.string().regex(/^(journal|item):[0-9a-f-]{36}$/)).min(1, "Tick at least one entry.").max(200).safeParse(f.getAll("entry")); if (!p.success) return bad(p.error); if (!lines.success) return bad(lines.error); if (!entries.success) return bad(entries.error);
  return run(p.data.company, "match_bank_lines", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_lines: [p.data.line, ...lines.data], p_entries: entries.data.map((x) => ({ kind: x.split(":")[0], id: x.split(":")[1] })) }, "Matched.", `bank/${p.data.account}`);
}
/** One click on a suggestion. The database checks it again, so an old page can't match the wrong thing. */
export async function acceptSuggestion(f: FormData): Promise<Result> {
  const p = fields(f, { account: id, line: id, kind: z.enum(["journal", "item", "document"]), target: id, contact: z.string(), amount: z.string().regex(/^\d+$/) }); if (!p.success) return bad(p.error); const v = p.data;
  return v.kind === "document" ? run(v.company, "pay_from_bank", { p_key: v.key, p_company: v.company, p_line: v.line, p_contact: v.contact, p_allocations: [{ document_id: v.target, amount: Number(v.amount) }] }, "") : run(v.company, "match_bank_lines", { p_key: v.key, p_company: v.company, p_account: v.account, p_lines: [v.line], p_entries: [{ kind: v.kind, id: v.target }] }, "");
}
export async function payFromBank(f: FormData): Promise<Result> {
  const p = fields(f, { account: id, line: id, contact: id }), to = []; if (!p.success) return bad(p.error);
  for (const [k, v] of f.entries()) { if (!k.startsWith("to_") || typeof v !== "string" || !v.trim()) continue; const n = parsePence(v), d = z.uuid().safeParse(k.slice(3)); if (n === null || !d.success) return no("Enter each amount like 1,250.00."); if (n) to.push({ document_id: d.data, amount: n }); }
  return run(p.data.company, "pay_from_bank", { p_key: p.data.key, p_company: p.data.company, p_line: p.data.line, p_contact: p.data.contact, p_allocations: to }, "Recorded.", `bank/${p.data.account}`);
}
export async function codeLine(f: FormData): Promise<Result> {
  const p = fields(f, { account: id, line: id }); if (!p.success) return bad(p.error); let raw: unknown; try { raw = JSON.parse(str(f, "splits")); } catch { return no("Reload the page and try again."); } const s = z.array(z.object({ account: z.string().max(40), amount: z.string().max(30), vat: z.string().max(20), note: z.string().max(400) })).min(1).max(50).safeParse(raw); if (!s.success) return bad(s.error); const splits = [];
  for (const [i, x] of s.data.entries()) { const n = parsePence(x.amount); if (!x.account) return no(`Line ${i + 1}: choose an account.`); if (!n) return no(`Line ${i + 1}: enter an amount such as 1,250.00.`); splits.push({ account_id: x.account, amount: n, vat_code: x.vat, description: x.note }); }
  return run(p.data.company, "code_bank_line", { p_key: p.data.key, p_company: p.data.company, p_line: p.data.line, p_splits: splits }, "Saved.", `bank/${p.data.account}`);
}
export async function transferLine(f: FormData): Promise<Result> { const p = fields(f, { account: id, line: id, other: z.uuid("Choose the other bank account.") }); if (!p.success) return bad(p.error); return run(p.data.company, "transfer_from_bank", { p_key: p.data.key, p_company: p.data.company, p_line: p.data.line, p_other: p.data.other }, "Saved.", `bank/${p.data.account}`); }
export async function recordTransfer(f: FormData): Promise<Result> { const p = fields(f, { from: id, to: id, date: dateSchema, reference: z.string() }), n = parsePence(str(f, "amount")); if (!p.success) return bad(p.error); if (!n) return no("Enter the amount, such as 1,250.00."); return run(p.data.company, "record_transfer", { p_key: p.data.key, p_company: p.data.company, p_from: p.data.from, p_to: p.data.to, p_date: p.data.date, p_amount: n, p_reference: p.data.reference }, "Saved.", "bank"); }
export async function undoMatch(f: FormData): Promise<Result> { const p = fields(f, { match: id, reason }); if (!p.success) return bad(p.error); return run(p.data.company, "undo_bank_match", { p_key: p.data.key, p_company: p.data.company, p_match: p.data.match, p_reason: p.data.reason }, "Undone."); }
export async function excludeLines(f: FormData): Promise<Result> { const p = fields(f, { account: id, reason }), l = many(f, "line"); if (!p.success) return bad(p.error); if (!l.success || !l.data.length) return no("Choose at least one line."); return run(p.data.company, "exclude_bank_lines", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_lines: l.data, p_reason: p.data.reason }, "Excluded.", `bank/${p.data.account}`); }
export async function restoreLine(f: FormData): Promise<Result> { const p = fields(f, { line: id }); if (!p.success) return bad(p.error); return run(p.data.company, "restore_bank_line", { p_key: p.data.key, p_company: p.data.company, p_line: p.data.line }, "Put back."); }

export async function finishReconciliation(f: FormData): Promise<Result> { const p = fields(f, { account: id, date: dateSchema }), n = parseSigned(str(f, "balance")); if (!p.success) return bad(p.error); if (n === null) return no("Enter the closing balance, such as 1,250.00 or -50.00."); return run(p.data.company, "finish_reconciliation", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_date: p.data.date, p_balance: n }, "Reconciled.", `bank/${p.data.account}/reconcile`); }
export async function undoReconciliation(f: FormData): Promise<Result> { const p = fields(f, { reconciliation: id, reason }); if (!p.success) return bad(p.error); return run(p.data.company, "undo_reconciliation", { p_key: p.data.key, p_company: p.data.company, p_reconciliation: p.data.reconciliation, p_reason: p.data.reason }, "Undone."); }
export async function saveBankDetails(f: FormData): Promise<Result> { const p = fields(f, { account: id, last4: z.string().trim().regex(/^(\d{4})?$/, "Enter only the last four digits of the account number.") }); if (!p.success) return bad(p.error); return run(p.data.company, "set_bank_details", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_last4: p.data.last4 }, "Saved."); }
export async function saveBroughtForward(f: FormData): Promise<Result> { const p = fields(f, { account: id, date: dateSchema, description: z.string(), direction: z.enum(["in", "out"]) }), n = parsePence(str(f, "amount")); if (!p.success) return bad(p.error); if (!n) return no("Enter the amount, such as 1,250.00."); return run(p.data.company, "save_bank_opening_item", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_date: p.data.date, p_description: p.data.description, p_amount: p.data.direction === "in" ? n : -n }, "Added."); }
export async function deleteBroughtForward(f: FormData): Promise<Result> { const p = fields(f, { item: id }); if (!p.success) return bad(p.error); return run(p.data.company, "delete_bank_opening_item", { p_key: p.data.key, p_company: p.data.company, p_item: p.data.item }, "Deleted."); }

/* ---------- rules ---------- */
export async function applyRules(f: FormData): Promise<Result> {
  const p = fields(f, { account: id }); if (!p.success) return bad(p.error); const { data, error } = await (await supabase()).schema("api").rpc("apply_bank_rules", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account, p_import: false }); if (error) return dbFailure(error);
  const r = applied.parse(data); revalidatePath(`/c/${p.data.company}`, "layout"); const first = r.problems[0], done = `${r.done} ${r.done === 1 ? "line" : "lines"} coded.`;
  if (first) return no(`${done} ${r.problems.length} could not be coded. ${first.description}: ${first.note}`); return { ok: true, message: `${done}${r.left ? ` ${r.left} more to go. Press the button again.` : ""}` };
}
const text = z.string(), way = z.enum(["in", "out"], "Choose money in or money out."), none = z.union([z.literal("").transform(() => null), id]);
export async function saveRule(f: FormData): Promise<Result> {
  const p = fields(f, { rule: none, version: z.union([z.literal("").transform(() => null), z.coerce.number().int()]), name: text, bank: none, direction: way, match_how: text, match_text: text, min: text, max: text, target: z.uuid("Choose an account."), vat: text, description: text }); if (!p.success) return bad(p.error); const v = p.data, amounts = [v.min, v.max].map((x) => (x.trim() ? parsePence(x) || undefined : null));
  if (amounts.includes(undefined)) return no("Enter each amount like 1,250.00.");
  return run(v.company, "save_bank_rule", { p_key: v.key, p_company: v.company, p_rule: v.rule, p_version: v.version, p_details: { name: v.name, bank_id: v.bank, direction: v.direction, match_how: v.match_how, match_text: v.match_text, min_amount: amounts[0], max_amount: amounts[1], account_id: v.target, vat_code: v.vat, description: v.description, on_import: f.get("on_import") === "on", is_active: v.rule ? f.get("is_active") === "on" : true } }, "Saved.", "bank-rules");
}
export async function moveRule(f: FormData): Promise<Result> { const p = fields(f, { rule: id, way: z.enum(["up", "down"]) }); if (!p.success) return bad(p.error); return run(p.data.company, "move_bank_rule", { p_key: p.data.key, p_company: p.data.company, p_rule: p.data.rule, p_up: p.data.way === "up" }, ""); }
export async function deleteRule(f: FormData): Promise<Result> { const p = fields(f, { rule: id }); if (!p.success) return bad(p.error); return run(p.data.company, "delete_bank_rule", { p_key: p.data.key, p_company: p.data.company, p_rule: p.data.rule }, "Deleted.", "bank-rules"); }
