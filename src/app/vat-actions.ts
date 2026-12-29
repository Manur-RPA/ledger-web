"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { dbFailure, type Result } from "@/lib/errors";
import { parseSigned } from "@/lib/money";
import { adjustmentKind, dateSchema, keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; }, no = (error: string): Result => ({ ok: false, error }), bad = (e: z.ZodError): Result => no(e.issues[0]?.message ?? "Check what you entered.");
const id = z.uuid("Reload the page and try again."), text = (name: string, max: number) => z.string().trim().min(1, `${name} is required.`).max(max, `${name} is too long (maximum ${max} characters).`), version = z.coerce.number().int();
const fields = <T extends z.ZodRawShape>(f: FormData, shape: T) => z.object({ key: keySchema, company: id, ...shape }).safeParse(Object.fromEntries(["key", "company", ...Object.keys(shape)].map((k) => [k, str(f, k)])));
async function run(company: string, fn: string, args: Record<string, unknown>, message: string, to?: (data: unknown) => string): Promise<Result> { const { data, error } = await (await supabase()).schema("api").rpc(fn, args); if (error) return dbFailure(error); revalidatePath(`/c/${company}`, "layout"); if (to) redirect(`/c/${company}/${to(data)}`); return { ok: true, message }; }

export async function startReturn(f: FormData): Promise<Result> { const p = fields(f, { start: dateSchema, end: dateSchema }); if (!p.success) return bad(p.error); return run(p.data.company, "create_vat_return", { p_key: p.data.key, p_company: p.data.company, p_start: p.data.start, p_end: p.data.end }, "", (d) => `vat/returns/${z.uuid().parse(d)}`); }
const STEPS = { prepare: "Prepared.", reopen: "Reopened.", approve: "Approved.", delete: "" } as const;
export async function stepReturn(f: FormData): Promise<Result> { const p = fields(f, { return: id, version, step: z.enum(["prepare", "reopen", "approve", "delete"]) }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, `${v.step}_vat_return`, { p_key: v.key, p_company: v.company, p_return: v.return, p_version: v.version }, STEPS[v.step], v.step === "delete" ? () => "vat/returns" : undefined); }
export async function recordFiling(f: FormData): Promise<Result> { const p = fields(f, { return: id, version, date: dateSchema, reference: text("HMRC's receipt reference", 60) }); if (!p.success) return bad(p.error); const v = p.data; return run(v.company, "record_vat_filing", { p_key: v.key, p_company: v.company, p_return: v.return, p_version: v.version, p_date: v.date, p_reference: v.reference }, "Recorded."); }
export async function addAdjustment(f: FormData): Promise<Result> {
  const p = fields(f, { kind: adjustmentKind, box: z.enum(["1", "4", "6", "7"], "Choose a box."), amount: z.string(), date: dateSchema, account: z.union([id, z.literal("")]), document: z.union([id, z.literal("")]), period: z.string().trim().max(60, "The period is too long (maximum 60 characters)."), discovered: z.union([dateSchema, z.literal("")]), reason: text("A reason", 500) }); if (!p.success) return bad(p.error);
  const v = p.data, amount = parseSigned(v.amount); if (!amount) return no("Enter an amount like 1,250.00. Start with a minus to reduce the box.");
  return run(v.company, "add_vat_adjustment", { p_key: v.key, p_company: v.company, p_kind: v.kind, p_box: Number(v.box), p_amount: amount, p_date: v.date, p_account: v.account || null, p_document: v.document || null, p_error_period: v.period || null, p_discovered: v.discovered || null, p_reason: v.reason }, "", () => "vat/adjustments");
}
export async function undoAdjustment(f: FormData): Promise<Result> { const p = fields(f, { adjustment: id, reason: text("A reason", 200) }); if (!p.success) return bad(p.error); return run(p.data.company, "undo_vat_adjustment", { p_key: p.data.key, p_company: p.data.company, p_adjustment: p.data.adjustment, p_reason: p.data.reason }, "Undone."); }
