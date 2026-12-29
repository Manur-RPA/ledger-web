import "server-only";
import { z } from "zod";
import { today } from "@/lib/format";
import { ACCOUNT_COLUMNS, accountRow, dateSchema, type Company } from "@/lib/schemas";
import type { supabase } from "@/lib/supabase/server";

export type Db = Awaited<ReturnType<typeof supabase>>;
export type Query = Promise<Record<string, string | string[] | undefined>>;
export async function getAccounts(db: Db, company: string) {
  const all: unknown[] = [];
  for (;;) {
    const ask = db.from("accounts").select(ACCOUNT_COLUMNS).eq("company_id", company).order("code"), { data, error } = await (all.length ? ask.range(all.length, all.length + PART - 1) : ask); if (error) throw new Error("The accounts could not be loaded.");
    all.push(...data); if (data.length < PART) return z.array(accountRow).parse(all);
  }
}
/** Supabase sends at most this many rows at a time and says nothing about the rest, so longer reports are fetched in parts. */
export const PART = 1000;
export async function report<T>(db: Db, fn: string, args: Record<string, unknown>, row: z.ZodType<T>): Promise<T[]> {
  const all: unknown[] = [];
  for (;;) {
    const ask = db.schema("api").rpc(fn, args), { data, error } = await (all.length ? ask.range(all.length, all.length + PART - 1) : ask); if (error) throw new Error("The report could not be loaded.");
    const got = z.array(z.unknown()).parse(data); all.push(...got); if (got.length < PART) return z.array(row).parse(all);
  }
}
export const one = (v: string | string[] | undefined) => (typeof v === "string" ? v : "");
const pad = (n: number) => String(n).padStart(2, "0");
/** The first day of the financial year that contains a date. */
export function yearStart(c: Pick<Company, "year_start_month" | "year_start_day">, date: string) {
  const s = `${pad(c.year_start_month)}-${pad(c.year_start_day)}`, y = Number(date.slice(0, 4)); return `${date.slice(5) >= s ? y : y - 1}-${s}`;
}
/** Dates from the address bar, or this financial year to today. */
export function range(c: Company, q: Record<string, string | string[] | undefined>) {
  const ok = (v: string | string[] | undefined) => { const r = dateSchema.safeParse(v); return r.success ? r.data : null; }, to = ok(q.to) ?? today(), from = ok(q.from) ?? yearStart(c, to);
  return from <= to ? { from, to } : { from: yearStart(c, to), to };
}
