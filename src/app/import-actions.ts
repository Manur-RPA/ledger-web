"use server";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireTwoStep } from "@/lib/auth";
import { dbFailure } from "@/lib/errors";
import { readBalances, readContacts, readOpeningItems } from "@/lib/imports";
import { bringIn, dateSchema, keySchema, type BringIn } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

export type Kind = "customers" | "suppliers" | "invoices" | "bills" | "balances";
export type Brought = { ok: true; result: BringIn; skipped: string[] } | { ok: false; error: string };
/** Reads the file and asks the database what each row would do. Saves only when save is true. Both use the same code. */
export async function bringInFile(company: string, kind: Kind, text: string, date: string, save: boolean, key: string): Promise<Brought> {
  const p = z.object({ company: z.uuid(), kind: z.enum(["customers", "suppliers", "invoices", "bills", "balances"]), text: z.string().max(2_000_000, "The file is larger than 2 MB."), key: keySchema }).safeParse({ company, kind, text, key }); if (!p.success) return { ok: false, error: p.error.issues[0]?.message ?? "The file could not be read." };
  const v = p.data, day = v.kind === "balances" ? dateSchema.safeParse(date) : null; if (day && !day.success) return { ok: false, error: "Choose the date of the trial balance." }; await requireTwoStep(`/c/${v.company}/home`);
  const r = v.kind === "balances" ? readBalances(v.text) : v.kind === "customers" || v.kind === "suppliers" ? readContacts(v.text) : readOpeningItems(v.text); if (r.problem) return { ok: false, error: r.problem };
  const side = v.kind === "customers" || v.kind === "invoices" ? "sales" : "purchases", fn = v.kind === "balances" ? "import_opening_balances" : v.kind === "customers" || v.kind === "suppliers" ? "import_contacts" : "import_opening_items";
  const { data, error } = await (await supabase()).schema("api").rpc(fn, { p_key: v.key, p_company: v.company, ...(day ? { p_date: day.data } : { p_side: side }), p_rows: r.rows, p_save: save === true }); if (error) { const f = dbFailure(error); return { ok: false, error: f.ok ? "" : f.error }; }
  if (save) revalidatePath(`/c/${v.company}`, "layout"); return { ok: true, result: bringIn.parse(data), skipped: r.skipped };
}
