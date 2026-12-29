"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { dbFailure, type Result } from "@/lib/errors";
import { parsePence } from "@/lib/money";
import { readAccounts, readItems } from "@/lib/quickbooks";
import { importResult, keySchema, type ImportResult } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; }, no = (error: string): Result => ({ ok: false, error }), bad = (e: z.ZodError): Result => no(e.issues[0]?.message ?? "Check what you entered.");
const id = z.uuid("Reload the page and try again."), maybe = z.union([z.literal("").transform(() => null), id]);
const fields = <T extends z.ZodRawShape>(f: FormData, shape: T) => z.object({ key: keySchema, company: id, ...shape }).safeParse(Object.fromEntries(["key", "company", ...Object.keys(shape)].map((k) => [k, str(f, k)])));
async function run(company: string, fn: string, args: Record<string, unknown>, message: string, to?: string): Promise<Result> { const { error } = await (await supabase()).schema("api").rpc(fn, args); if (error) return dbFailure(error); revalidatePath(`/c/${company}`, "layout"); if (to) redirect(`/c/${company}/${to}`); return { ok: true, message }; }

export async function saveTerm(f: FormData): Promise<Result> { const p = fields(f, { term: maybe, name: z.string(), days: z.string().trim().regex(/^\d{1,3}$/, "Enter the number of days, such as 14.") }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "save_payment_term", { p_key: v.key, p_company: v.company, p_term: v.term, p_name: v.name, p_days: Number(v.days), p_default: f.get("default") === "on", p_active: v.term ? f.get("active") === "on" : true }, "Saved."); }
export async function saveMethod(f: FormData): Promise<Result> { const p = fields(f, { method: maybe, name: z.string() }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "save_payment_method", { p_key: v.key, p_company: v.company, p_method: v.method, p_name: v.name, p_active: v.method ? f.get("active") === "on" : true }, "Saved."); }
export async function setPaymentDetails(f: FormData): Promise<Result> { const p = fields(f, { version: z.coerce.number().int(), details: z.string() }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "set_payment_details", { p_key: v.key, p_company: v.company, p_version: v.version, p_details: v.details }, "Saved. New invoices and statements show this."); }

export async function saveItem(f: FormData): Promise<Result> {
  const p = fields(f, { item: maybe, version: z.union([z.literal("").transform(() => null), z.coerce.number().int()]) }); if (!p.success) return bad(p.error); const v = p.data, prices: Record<string, number | null> = {};
  for (const [k, name] of [["sales_price", "price"], ["purchase_price", "cost"]] as const) { const t = str(f, k).trim(), n = t ? parsePence(t) : null; if (t && n === null) return no(`Enter the ${name} in pounds, such as 1,250.00.`); prices[k] = n; }
  const text = Object.fromEntries(["name", "code", "sales_description", "sales_account_id", "sales_vat", "purchase_description", "purchase_account_id", "purchase_vat"].map((k) => [k, str(f, k)]));
  return run(v.company, "save_item", { p_key: v.key, p_company: v.company, p_item: v.item, p_version: v.version, p_details: { ...text, ...prices, is_active: v.item ? f.get("is_active") === "on" : true } }, "Saved.", "items");
}

export type Imported = { ok: true; result: ImportResult; skipped: string[] } | { ok: false; error: string };
/** Reads the file and asks the database what each row would do. Saves only when save is true. Both use the same code. */
export async function importList(company: string, kind: "accounts" | "items", text: string, vat: string, save: boolean, key: string): Promise<Imported> {
  const p = z.object({ company: id, kind: z.enum(["accounts", "items"]), text: z.string().max(2_000_000, "The file is larger than 2 MB."), vat: z.string().max(20), key: keySchema }).safeParse({ company, kind, text, vat, key }); if (!p.success) return { ok: false, error: p.error.issues[0]?.message ?? "The file could not be read." };
  const r = p.data.kind === "accounts" ? readAccounts(p.data.text) : readItems(p.data.text); if (r.problem) return { ok: false, error: r.problem };
  const { data, error } = await (await supabase()).schema("api").rpc(`import_${p.data.kind}`, { p_key: p.data.key, p_company: p.data.company, p_rows: r.rows, p_save: save === true, ...(p.data.kind === "items" ? { p_vat: p.data.vat || null } : {}) });
  if (error) { const f = dbFailure(error); return { ok: false, error: f.ok ? "" : f.error }; } if (save) revalidatePath(`/c/${p.data.company}`, "layout"); return { ok: true, result: importResult.parse(data), skipped: r.skipped };
}
export async function removeAttachment(f: FormData): Promise<Result> { const p = fields(f, { file: id, reason: z.string().trim().min(1, "A reason is required.").max(200, "The reason is too long (maximum 200 characters).") }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "remove_attachment", { p_key: v.key, p_company: v.company, p_attachment: v.file, p_reason: v.reason }, "Removed."); }
