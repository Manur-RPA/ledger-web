"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireTwoStep } from "@/lib/auth";
import { dbFailure, type Result } from "@/lib/errors";
import { parsePence } from "@/lib/money";
import { dateSchema, keySchema, periodSchema, subtypeSchema, taxSchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; };
const bad = (e: z.ZodError): Result => ({ ok: false, error: e.issues[0]?.message ?? "Check what you entered." });
const stale = "Reload the page and try again.", id = z.uuid(stale), version = z.coerce.number(stale).int(stale).positive(stale), optionalId = z.union([z.literal("").transform(() => null), z.uuid()]);
/** Calls one database function as the signed-in user. */
async function call(fn: string, args: Record<string, unknown>): Promise<{ data: unknown; failure?: Result }> {
  const { data, error } = await (await supabase()).schema("api").rpc(fn, args);
  return error ? { data: null, failure: dbFailure(error) } : { data };
}
const outcome = z.object({ status: z.enum(["draft", "submitted", "posted"]), draft_id: z.uuid(), journal_id: z.uuid().optional() });
const goTo = (company: string, data: unknown) => { const r = outcome.parse(data); revalidatePath(`/c/${company}`, "layout"); redirect(r.journal_id ? `/c/${company}/journals/${r.journal_id}` : `/c/${company}/journals/drafts/${r.draft_id}`); };

/* ---------- journals ---------- */
const line = z.object({ account: z.string().max(40), note: z.string().max(400), debit: z.string().max(30), credit: z.string().max(30) });
export async function saveJournal(f: FormData): Promise<Result> {
  let raw: unknown; try { raw = JSON.parse(str(f, "lines")); } catch { return { ok: false, error: stale }; }
  const p = z.object({ key: keySchema, company: id, draft: optionalId, version: z.union([z.literal("").transform(() => null), version]), kind: z.enum(["manual", "opening"]), date: dateSchema, description: z.string().trim().max(300, "The description is too long (maximum 300 characters)."), lines: z.array(line).max(500, "A journal can have up to 500 lines.") })
    .safeParse({ key: str(f, "key"), company: str(f, "company"), draft: str(f, "draft"), version: str(f, "version"), kind: str(f, "kind"), date: str(f, "date"), description: str(f, "description"), lines: raw });
  if (!p.success) return bad(p.error);
  const v = p.data, lines = [];
  if (v.kind === "manual" && !v.description) return { ok: false, error: "Description is required." };
  for (const [i, l] of v.lines.entries()) {
    const debit = l.debit.trim() ? parsePence(l.debit) : 0, credit = l.credit.trim() ? parsePence(l.credit) : 0;
    if (debit === null || credit === null) return { ok: false, error: `Line ${i + 1}: enter a positive amount, such as 1,250.00.` };
    if (l.account || debit || credit) lines.push({ account_id: l.account, debit, credit, description: l.note });
  }
  await requireTwoStep(`/c/${v.company}/journals`);
  const r = await call("save_journal_draft", { p_key: v.key, p_company: v.company, p_draft: v.draft, p_version: v.version, p_kind: v.kind, p_date: v.date, p_description: v.description, p_lines: lines, p_submit: str(f, "intent") === "post" });
  return r.failure ?? goTo(v.company, r.data);
}
const onDraft = (f: FormData) => z.object({ key: keySchema, company: id, draft: id, version }).safeParse({ key: str(f, "key"), company: str(f, "company"), draft: str(f, "draft"), version: str(f, "version") });
async function draftAction(f: FormData, fn: string, extra: Record<string, unknown>, message: string, away = false): Promise<Result> {
  const p = onDraft(f); if (!p.success) return bad(p.error);
  const r = await call(fn, { p_key: p.data.key, p_draft: p.data.draft, p_version: p.data.version, ...extra }); if (r.failure) return r.failure;
  if (r.data) return goTo(p.data.company, r.data);
  revalidatePath(`/c/${p.data.company}`, "layout"); if (away) redirect(`/c/${p.data.company}/journals`);
  return { ok: true, message };
}
export const approveDraft = async (f: FormData) => draftAction(f, "approve_journal_draft", {}, "Approved.");
export const rejectDraft = async (f: FormData) => draftAction(f, "reject_journal_draft", { p_reason: str(f, "reason") }, "Rejected.");
export const withdrawDraft = async (f: FormData) => draftAction(f, "withdraw_journal_draft", {}, "Taken back.", str(f, "kind") === "reversal");
export const deleteDraft = async (f: FormData) => draftAction(f, "delete_journal_draft", {}, "Deleted.", true);
export async function reverseJournal(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: id, journal: id, date: dateSchema, reason: z.string().trim().min(1, "A reason is required.").max(200, "The reason is too long (maximum 200 characters).") }).safeParse({ key: str(f, "key"), company: str(f, "company"), journal: str(f, "journal"), date: str(f, "date"), reason: str(f, "reason") });
  if (!p.success) return bad(p.error);
  const r = await call("reverse_journal", { p_key: p.data.key, p_company: p.data.company, p_journal: p.data.journal, p_date: p.data.date, p_reason: p.data.reason });
  return r.failure ?? goTo(p.data.company, r.data);
}
export async function setApprovalLimit(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: id, version }).safeParse({ key: str(f, "key"), company: str(f, "company"), version: str(f, "version") }), text = str(f, "limit").trim(), limit = text ? parsePence(text) : null;
  if (!p.success) return bad(p.error); if (text && limit === null) return { ok: false, error: "Enter an amount, such as 500.00." };
  const r = await call("set_journal_approval_limit", { p_key: p.data.key, p_company: p.data.company, p_version: p.data.version, p_limit: limit }); if (r.failure) return r.failure;
  revalidatePath(`/c/${p.data.company}`, "layout"); return { ok: true, message: "Approval limit saved." };
}

/* ---------- accounts and periods ---------- */
export async function saveAccount(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: id, account: optionalId, code: z.string(), name: z.string(), subtype: subtypeSchema, parent: optionalId, tax: taxSchema }).safeParse({ key: str(f, "key"), company: str(f, "company"), account: str(f, "account"), code: str(f, "code"), name: str(f, "name"), subtype: str(f, "subtype"), parent: str(f, "parent"), tax: str(f, "tax") });
  if (!p.success) return bad(p.error);
  const v = p.data, common = { p_key: v.key, p_company: v.company, p_code: v.code, p_name: v.name, p_subtype: v.subtype, p_parent: v.parent, p_tax_behaviour: v.tax };
  const r = v.account ? await call("update_account", { ...common, p_account: v.account, p_active: f.get("active") === "on" }) : await call("create_account", { ...common, p_is_bank: f.get("bank") === "on" });
  if (r.failure) return r.failure;
  revalidatePath(`/c/${v.company}`, "layout"); redirect(`/c/${v.company}/accounts`);
}
export async function deleteAccount(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: id, account: id }).safeParse({ key: str(f, "key"), company: str(f, "company"), account: str(f, "account") }); if (!p.success) return bad(p.error);
  const r = await call("delete_account", { p_key: p.data.key, p_company: p.data.company, p_account: p.data.account }); if (r.failure) return r.failure;
  revalidatePath(`/c/${p.data.company}`, "layout"); redirect(`/c/${p.data.company}/accounts`);
}
export async function setPeriod(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: id, start: dateSchema, status: periodSchema }).safeParse({ key: str(f, "key"), company: str(f, "company"), start: str(f, "start"), status: str(f, "status") }); if (!p.success) return bad(p.error);
  const r = await call("set_period_status", { p_key: p.data.key, p_company: p.data.company, p_start: p.data.start, p_status: p.data.status, p_reason: str(f, "reason") }); if (r.failure) return r.failure;
  revalidatePath(`/c/${p.data.company}`, "layout"); return { ok: true, message: "Period changed." };
}
