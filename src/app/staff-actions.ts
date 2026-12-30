"use server";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireTwoStep } from "@/lib/auth";
import { dbFailure, type Result } from "@/lib/errors";
import { dateSchema, keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const whole = (what: string) => z.string().transform((v) => v.replace(/[,\s]/g, "")).pipe(z.string().regex(/^\d{1,7}$/, `${what} must be a whole number.`)).transform(Number), base = { key: keySchema, company: z.uuid("Reload the page and try again.") };
const bad = (e: z.ZodError): Result => ({ ok: false, error: e.issues[0]?.message ?? "Check what you entered." });
async function run(fn: string, args: Record<string, unknown>, message: string): Promise<Result> { await requireTwoStep("/staff"); const { error } = await (await supabase()).schema("api").rpc(fn, args); if (error) return dbFailure(error); revalidatePath("/staff"); return { ok: true, message }; }
export async function setLicence(f: FormData): Promise<Result> {
  const p = z.object({ ...base, ends_on: dateSchema, per_minute: whole("Requests a minute"), per_day: whole("Requests a day"), note: z.string().max(200, "The note is too long (maximum 200 characters).") }).safeParse(Object.fromEntries(f)); if (!p.success) return bad(p.error); const v = p.data;
  return run("staff_set_licence", { p_key: v.key, p_company: v.company, p_ends_on: v.ends_on, p_per_minute: v.per_minute, p_per_day: v.per_day, p_note: v.note }, "Saved.");
}
export async function endLicence(f: FormData): Promise<Result> { const p = z.object(base).safeParse(Object.fromEntries(f)); if (!p.success) return bad(p.error); return run("staff_end_licence", { p_key: p.data.key, p_company: p.data.company }, "Ended."); }
