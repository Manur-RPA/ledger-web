"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { PERMISSIONS, type Permission } from "@/lib/api/spec";
import { requireTwoStep } from "@/lib/auth";
import { dbFailure, type Result } from "@/lib/errors";
import { keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const stale = "Reload the page and try again.", base = z.object({ key: keySchema, company: z.uuid(stale) }), made = z.object({ hint: z.string(), token: z.string().optional() });
const bad = (e: z.ZodError): Result => ({ ok: false, error: e.issues[0]?.message ?? stale });
async function call(company: string, fn: string, args: Record<string, unknown>) { await requireTwoStep(`/c/${company}/developers`); const { data, error } = await (await supabase()).schema("api").rpc(fn, args); if (!error) revalidatePath(`/c/${company}/developers`); return error ? { failure: dbFailure(error) } : { data: data as unknown }; }
/** The key is shown once. If the first answer was lost on the way, the key exists but nobody has seen it, so the person must make another. */
function shown(data: unknown): Result { const k = made.parse(data); return k.token ? { ok: true, data: { token: k.token } } : { ok: false, error: `The key ${k.hint} was made, but it can't be shown again. Stop it, then make another.` }; }

export async function createApiKey(f: FormData): Promise<Result> {
  const p = base.extend({ name: z.string().trim().min(1, "Name the key after what will use it.").max(60, "Use a shorter name."), permissions: z.array(z.enum(Object.keys(PERMISSIONS) as [Permission])).min(1, "Choose at least one thing the key may do."), days: z.coerce.number() }).safeParse({ ...Object.fromEntries(["key", "company", "name", "days"].map((k) => [k, f.get(k)])), permissions: f.getAll("permissions") }); if (!p.success) return bad(p.error);
  const v = p.data, r = await call(v.company, "create_api_key", { p_key: v.key, p_company: v.company, p_name: v.name, p_permissions: v.permissions, p_days: v.days }); return r.failure ?? shown(r.data);
}
const one = (f: FormData) => base.extend({ id: z.uuid(stale) }).safeParse(Object.fromEntries(f));
export async function replaceApiKey(f: FormData): Promise<Result> { const p = one(f); if (!p.success) return bad(p.error); const v = p.data, r = await call(v.company, "replace_api_key", { p_key: v.key, p_company: v.company, p_id: v.id }); return r.failure ?? shown(r.data); }
export async function stopApiKey(f: FormData): Promise<Result> { const p = one(f); if (!p.success) return bad(p.error); const v = p.data, r = await call(v.company, "stop_api_key", { p_key: v.key, p_company: v.company, p_id: v.id }); return r.failure ?? { ok: true, message: "Stopped." }; }
export async function createTestCompany(f: FormData): Promise<Result> { const p = base.safeParse(Object.fromEntries(f)); if (!p.success) return bad(p.error); const v = p.data, r = await call(v.company, "create_test_company", { p_key: v.key, p_company: v.company }); if (r.failure) return r.failure; redirect(`/c/${z.uuid().parse(r.data)}/developers`); }
