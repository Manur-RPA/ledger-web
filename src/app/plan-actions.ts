"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireTwoStep } from "@/lib/auth";
import { journalLine, readDetails, readJournalLines } from "@/lib/document-input";
import { dbFailure, type Result } from "@/lib/errors";
import { dateSchema, keySchema, quoteStatus, repeatKind, repeatStatus, repeatUnit } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const stale = "Reload the page and try again.", str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; }, no = (error: string): Result => ({ ok: false, error }), bad = (e: z.ZodError): Result => no(e.issues[0]?.message ?? "Check what you entered.");
const id = z.uuid(stale), maybe = z.union([z.literal("").transform(() => null), id]), version = z.coerce.number(stale).int(stale).positive(stale), maybeVersion = z.union([z.literal("").transform(() => null), version]);
const fields = <T extends z.ZodRawShape>(f: FormData, shape: T) => z.object({ key: keySchema, company: id, ...shape }).safeParse(Object.fromEntries(["key", "company", ...Object.keys(shape)].map((k) => [k, str(f, k)])));
async function call(fn: string, args: Record<string, unknown>): Promise<{ data: unknown; failure?: Result }> { const { data, error } = await (await supabase()).schema("api").rpc(fn, args); return error ? { data: null, failure: dbFailure(error) } : { data }; }
async function run(company: string, fn: string, args: Record<string, unknown>, message: string, to?: string): Promise<Result> { const r = await call(fn, args); if (r.failure) return r.failure; revalidatePath(`/c/${company}`, "layout"); if (to) redirect(`/c/${company}/${to}`); return { ok: true, message }; }

/* ---------- quotes ---------- */
export async function saveQuote(f: FormData): Promise<Result> {
  const p = fields(f, { quote: maybe, version: maybeVersion, expires_on: dateSchema }); if (!p.success) return bad(p.error); const d = readDetails(str(f, "details")); if ("error" in d) return no(d.error); const v = p.data; await requireTwoStep(`/c/${v.company}/quotes`);
  const r = await call("save_quote", { p_key: v.key, p_company: v.company, p_quote: v.quote, p_version: v.version, p_details: { ...d.value, expires_on: v.expires_on }, p_send: str(f, "intent") === "send" }); if (r.failure) return r.failure; revalidatePath(`/c/${v.company}`, "layout"); redirect(`/c/${v.company}/quotes/${id.parse(r.data)}`);
}
export async function setQuoteStatus(f: FormData): Promise<Result> { const p = fields(f, { quote: id, version, status: quoteStatus, note: z.string() }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "set_quote_status", { p_key: v.key, p_quote: v.quote, p_version: v.version, p_status: v.status, p_note: v.note }, "Saved."); }
export async function quoteToInvoice(f: FormData): Promise<Result> {
  const p = fields(f, { quote: id, version, date: dateSchema }); if (!p.success) return bad(p.error); const v = p.data, r = await call("quote_to_invoice", { p_key: v.key, p_quote: v.quote, p_version: v.version, p_date: v.date }); if (r.failure) return r.failure;
  const made = z.object({ document_id: z.uuid(), changed: z.boolean() }).parse(r.data); revalidatePath(`/c/${v.company}`, "layout"); redirect(`/c/${v.company}/invoices/${made.document_id}${made.changed ? "?price=changed" : ""}`);
}
export async function deleteQuote(f: FormData): Promise<Result> { const p = fields(f, { quote: id, version }); if (!p.success) return bad(p.error); return run(p.data.company, "delete_quote", { p_key: p.data.key, p_quote: p.data.quote, p_version: p.data.version }, "Deleted.", "quotes"); }

/* ---------- repeating entries ---------- */
export async function saveRepeat(f: FormData): Promise<Result> {
  const p = fields(f, { repeat: maybe, version: maybeVersion, repeats: repeatKind, name: z.string().trim().min(1, "Name is required."), every: z.string().trim().regex(/^\d{1,2}$/, "Enter how often as a whole number, such as 1."), unit: repeatUnit, next_date: dateSchema, last_date: z.union([z.literal("").transform(() => null), dateSchema]) }); if (!p.success) return bad(p.error); const v = p.data; let details: object;
  if (v.repeats === "journal") {
    let raw: unknown; try { raw = JSON.parse(str(f, "lines")); } catch { return no(stale); } const typed = z.array(journalLine).max(500, "A journal can have up to 500 lines.").safeParse(raw); if (!typed.success) return bad(typed.error); const lines = readJournalLines(typed.data); if ("error" in lines) return no(lines.error);
    details = { description: str(f, "description"), lines: lines.value, reverse_next_month: f.get("reverse_next_month") === "on" };
  } else { const d = readDetails(str(f, "details")); if ("error" in d) return no(d.error); details = d.value; }
  await requireTwoStep(`/c/${v.company}/repeating`); const r = await call("save_repeat", { p_key: v.key, p_company: v.company, p_repeat: v.repeat, p_version: v.version, p_kind: v.repeats, p_name: v.name, p_details: details, p_timing: { every: Number(v.every), unit: v.unit, month_end: f.get("month_end") === "on", next_date: v.next_date, last_date: v.last_date } });
  if (r.failure) return r.failure; revalidatePath(`/c/${v.company}`, "layout"); redirect(`/c/${v.company}/repeating/${id.parse(r.data)}?saved=1`);
}
const outcome = z.object({ made: z.number(), more: z.boolean(), problems: z.array(z.object({ name: z.string(), note: z.string() })) });
export async function runRepeats(f: FormData): Promise<Result> {
  const p = fields(f, { repeat: maybe }); if (!p.success) return bad(p.error); const r = await call("run_repeats", { p_key: p.data.key, p_company: p.data.company, p_repeat: p.data.repeat }); if (r.failure) return r.failure; const o = outcome.parse(r.data); revalidatePath(`/c/${p.data.company}`, "layout");
  const done = `${o.made} ${o.made === 1 ? "draft" : "drafts"} made. Nothing is posted until someone approves it.`; if (o.problems.length) return no(`${done} ${o.problems.length} could not be made: ${o.problems.map((x) => `${x.name} (${x.note})`).join(" ")}`); return { ok: true, message: `${done}${o.more ? " More are due. Press the button again." : ""}` };
}
const one = (f: FormData) => fields(f, { repeat: id, version });
export async function skipRepeat(f: FormData): Promise<Result> { const p = one(f); if (!p.success) return bad(p.error); return run(p.data.company, "skip_repeat", { p_key: p.data.key, p_company: p.data.company, p_repeat: p.data.repeat, p_version: p.data.version }, "Skipped."); }
export async function setRepeatStatus(f: FormData): Promise<Result> { const p = fields(f, { repeat: id, version, status: repeatStatus }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "set_repeat_status", { p_key: v.key, p_company: v.company, p_repeat: v.repeat, p_version: v.version, p_status: v.status }, "Saved."); }
export async function deleteRepeat(f: FormData): Promise<Result> { const p = one(f); if (!p.success) return bad(p.error); return run(p.data.company, "delete_repeat", { p_key: p.data.key, p_company: p.data.company, p_repeat: p.data.repeat, p_version: p.data.version }, "Deleted.", "repeating"); }
