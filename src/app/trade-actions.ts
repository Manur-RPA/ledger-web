"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireTwoStep } from "@/lib/auth";
import { dbFailure, type Result } from "@/lib/errors";
import { readDetails as details } from "@/lib/document-input";
import { parsePence } from "@/lib/money";
import { DOCS, dateSchema, docTypeSchema, keySchema, sideSchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; };
const stale = "Reload the page and try again.", id = z.uuid(stale), optionalId = z.union([z.literal("").transform(() => null), z.uuid(stale)]), version = z.coerce.number(stale).int(stale).positive(stale), optionalVersion = z.union([z.literal("").transform(() => null), version]);
const bad = (e: z.ZodError): Result => ({ ok: false, error: e.issues[0]?.message ?? "Check what you entered." }), no = (error: string): Result => ({ ok: false, error });
async function call(fn: string, args: Record<string, unknown>): Promise<{ data: unknown; failure?: Result }> { const { data, error } = await (await supabase()).schema("api").rpc(fn, args); return error ? { data: null, failure: dbFailure(error) } : { data }; }
const fields = <T extends z.ZodRawShape>(f: FormData, shape: T) => z.object({ key: keySchema, company: id, ...shape }).safeParse(Object.fromEntries(["key", "company", ...Object.keys(shape)].map((k) => [k, str(f, k)])));
const refresh = (company: string) => revalidatePath(`/c/${company}`, "layout");
const reasonSchema = z.string().trim().min(1, "A reason is required.").max(200, "The reason is too long (maximum 200 characters).");
const amountOf = (f: FormData, k = "amount") => { const n = parsePence(str(f, k)); return n ? n : null; };
/** Runs an action that changes one thing and stays on the page. */
async function run(company: string, fn: string, args: Record<string, unknown>, message: string, to?: string): Promise<Result> { const r = await call(fn, args); if (r.failure) return r.failure; refresh(company); if (to) redirect(`/c/${company}/${to}`); return { ok: true, message }; }

/* ---------- contacts ---------- */
export async function saveContact(f: FormData): Promise<Result> {
  const p = fields(f, { contact: optionalId, version: optionalVersion, terms_days: z.string().trim().regex(/^\d{0,3}$/, "Payment terms must be a number of days.") }); if (!p.success) return bad(p.error);
  const v = p.data, limit = str(f, "credit_limit").trim(), pence = limit ? parsePence(limit) : null; if (limit && pence === null) return no("Enter a credit limit such as 1,000.00.");
  const text = Object.fromEntries(["name", "email", "phone", "address", "delivery_address", "vat_number"].map((k) => [k, str(f, k)]));
  const r = await call("save_contact", { p_key: v.key, p_company: v.company, p_contact: v.contact, p_version: v.version, p_details: { ...text, terms_days: v.terms_days, credit_limit: pence, is_customer: f.get("is_customer") === "on", is_supplier: f.get("is_supplier") === "on", is_active: v.contact ? f.get("is_active") === "on" : true } });
  if (r.failure) return r.failure; refresh(v.company); redirect(`/c/${v.company}/contacts/${id.parse(r.data)}`);
}
export async function deleteContact(f: FormData): Promise<Result> { const p = fields(f, { contact: id }); if (!p.success) return bad(p.error); return run(p.data.company, "delete_contact", { p_key: p.data.key, p_company: p.data.company, p_contact: p.data.contact }, "Deleted.", "customers"); }

/* ---------- documents ---------- */
export type Preview = { due_date: string; net: number; vat: number; total: number; lines: { net: number }[] };
const previewSchema = z.object({ due_date: z.string(), net: z.number(), vat: z.number(), total: z.number(), lines: z.array(z.object({ net: z.number() })) });
/** The totals shown while typing. They come from the same database function that approves the document. */
export async function previewDocument(company: string, type: string, raw: string): Promise<Preview | null> {
  const c = id.safeParse(company), t = docTypeSchema.safeParse(type), d = details(String(raw).slice(0, 100_000)); if (!c.success || !t.success || "error" in d) return null;
  const r = await call("preview_document", { p_company: c.data, p_type: t.data, p_details: d.value }); return r.failure ? null : previewSchema.parse(r.data);
}
export async function saveDocument(f: FormData): Promise<Result> {
  const p = fields(f, { document: optionalId, version: optionalVersion, type: docTypeSchema }); if (!p.success) return bad(p.error);
  const d = details(str(f, "details")); if ("error" in d) return no(d.error); const v = p.data; await requireTwoStep(`/c/${v.company}/${DOCS[v.type].slug}`);
  const r = await call("save_document", { p_key: v.key, p_company: v.company, p_document: v.document, p_version: v.version, p_type: v.type, p_details: d.value, p_submit: str(f, "intent") === "approve", p_over_limit: f.get("over_limit") === "on" });
  if (r.failure) return r.failure; refresh(v.company); const made = z.object({ document_id: z.uuid() }).parse(r.data).document_id, path = `/c/${v.company}/${DOCS[v.type].slug}/${made}`; if (str(f, "stay")) return { ok: true, data: { path, id: made } }; redirect(path);
}
async function onDocument(f: FormData, fn: string, extra: (f: FormData) => Record<string, unknown>, message: string, away = false): Promise<Result> {
  const p = fields(f, { document: id, version, type: docTypeSchema }); if (!p.success) return bad(p.error); const v = p.data;
  return run(v.company, fn, { p_key: v.key, p_document: v.document, p_version: v.version, ...extra(f) }, message, away ? DOCS[v.type].slug : undefined);
}
export const approveDocument = async (f: FormData) => onDocument(f, "approve_document", (x) => ({ p_over_limit: x.get("over_limit") === "on" }), "Approved.");
export const rejectDocument = async (f: FormData) => onDocument(f, "reject_document", (x) => ({ p_reason: str(x, "reason") }), "Rejected.");
export const withdrawDocument = async (f: FormData) => onDocument(f, "withdraw_document", () => ({}), "Taken back.");
export const deleteDocument = async (f: FormData) => onDocument(f, "delete_document", () => ({}), "Deleted.", true);
export async function voidDocument(f: FormData): Promise<Result> { const d = dateSchema.safeParse(str(f, "date")); if (!d.success) return bad(d.error); return onDocument(f, "void_document", (x) => ({ p_date: d.data, p_reason: str(x, "reason") }), "Voided."); }
export async function setDocumentLimit(f: FormData): Promise<Result> {
  const p = fields(f, { version }), text = str(f, "limit").trim(), limit = text ? parsePence(text) : null; if (!p.success) return bad(p.error); if (text && limit === null) return no("Enter an amount, such as 500.00.");
  return run(p.data.company, "set_document_approval_limit", { p_key: p.data.key, p_company: p.data.company, p_version: p.data.version, p_limit: limit }, "Approval limit saved.");
}

/* ---------- payments ---------- */
/** Reads the amounts typed next to each unpaid document. */
function targets(f: FormData): { list: { document_id: string; amount: number }[] } | { error: string } {
  const list = []; for (const [k, v] of f.entries()) { if (!k.startsWith("to_") || typeof v !== "string" || !v.trim()) continue; const n = parsePence(v), d = z.uuid().safeParse(k.slice(3)); if (n === null || !d.success) return { error: "Enter each amount to allocate like 1,250.00." }; if (n) list.push({ document_id: d.data, amount: n }); }
  return { list };
}
export async function recordPayment(f: FormData): Promise<Result> {
  const p = fields(f, { side: sideSchema, contact: id, bank: id, date: dateSchema, reference: z.string(), method: optionalId }), amount = amountOf(f), t = targets(f); if (!p.success) return bad(p.error); if (!amount) return no("Enter the amount, such as 1,250.00."); if ("error" in t) return no(t.error); const v = p.data;
  const r = await call("record_payment", { p_key: v.key, p_company: v.company, p_side: v.side, p_contact: v.contact, p_bank: v.bank, p_date: v.date, p_amount: amount, p_reference: v.reference, p_allocations: t.list, p_method: v.method });
  if (r.failure) return r.failure; refresh(v.company); redirect(`/c/${v.company}/payments/${id.parse(r.data)}`);
}
const from = { from_kind: z.enum(["payment", "document"]), from: id };
export async function allocate(f: FormData): Promise<Result> { const p = fields(f, from), t = targets(f); if (!p.success) return bad(p.error); if ("error" in t) return no(t.error); return run(p.data.company, "allocate", { p_key: p.data.key, p_company: p.data.company, p_from_kind: p.data.from_kind, p_from: p.data.from, p_allocations: t.list }, "Allocated."); }
export async function removeAllocation(f: FormData): Promise<Result> { const p = fields(f, { allocation: id }); if (!p.success) return bad(p.error); return run(p.data.company, "remove_allocation", { p_key: p.data.key, p_company: p.data.company, p_allocation: p.data.allocation }, "Removed."); }
export async function recordRefund(f: FormData): Promise<Result> {
  const p = fields(f, { ...from, bank: id, date: dateSchema, reference: z.string() }), amount = amountOf(f); if (!p.success) return bad(p.error); if (!amount) return no("Enter the amount, such as 1,250.00."); const v = p.data;
  const r = await call("record_refund", { p_key: v.key, p_company: v.company, p_from_kind: v.from_kind, p_from: v.from, p_bank: v.bank, p_date: v.date, p_amount: amount, p_reference: v.reference }); if (r.failure) return r.failure; refresh(v.company); redirect(`/c/${v.company}/payments/${id.parse(r.data)}`);
}
export async function writeOff(f: FormData): Promise<Result> {
  const p = fields(f, { document: id, date: dateSchema, reason: reasonSchema }), amount = amountOf(f); if (!p.success) return bad(p.error); if (!amount) return no("Enter the amount, such as 1,250.00.");
  return run(p.data.company, "write_off", { p_key: p.data.key, p_company: p.data.company, p_document: p.data.document, p_date: p.data.date, p_amount: amount, p_reason: p.data.reason }, "Written off.");
}
export async function reversePayment(f: FormData): Promise<Result> { const p = fields(f, { payment: id, date: dateSchema, reason: reasonSchema }); if (!p.success) return bad(p.error); return run(p.data.company, "reverse_payment", { p_key: p.data.key, p_company: p.data.company, p_payment: p.data.payment, p_date: p.data.date, p_reason: p.data.reason }, "Reversed."); }
export async function saveOpeningItem(f: FormData): Promise<Result> {
  const p = fields(f, { type: z.enum(["invoice", "sales_credit", "bill", "supplier_credit", "customer_advance", "supplier_prepayment"], "Choose a type."), contact: z.uuid("Choose a contact."), date: dateSchema, due: z.union([z.literal("").transform(() => null), dateSchema]), reference: z.string() }), amount = amountOf(f); if (!p.success) return bad(p.error); if (!amount) return no("Enter the amount still unpaid, such as 1,250.00."); const v = p.data;
  return run(v.company, "save_opening_item", { p_key: v.key, p_company: v.company, p_type: v.type, p_contact: v.contact, p_date: v.date, p_due: v.due, p_reference: v.reference, p_amount: amount }, "Entered.");
}
