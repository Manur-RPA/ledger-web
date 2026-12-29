import "server-only";
import { z } from "zod";
import { earlier, readAgainst } from "@/lib/compare";
import { one, range, type Db } from "@/lib/ledger";
import { balanceSheet, profitAndLoss, vatFigures, type Company } from "@/lib/schemas";

/** Runs a report that comes back as one object. */
export async function single<T>(db: Db, fn: string, args: Record<string, unknown>, shape: z.ZodType<T>): Promise<T> {
  const { data, error } = await db.schema("api").rpc(fn, args); if (error) throw new Error("The report could not be loaded."); return shape.parse(data);
}
type Q = Record<string, string | string[] | undefined>;
/** The dates chosen on a report, with the earlier dates to put beside them. */
export function chosen(c: Company, q: Q) { const r = range(c, q), against = readAgainst(one(q.against)); return { ...r, against, before: earlier(r.from, r.to, against) }; }
export const loadProfit = (db: Db, c: Company, d: ReturnType<typeof chosen>) => single(db, "profit_and_loss", { p_company: c.id, p_from: d.from, p_to: d.to, p_from2: d.before?.from ?? null, p_to2: d.before?.to ?? null }, profitAndLoss);
export const loadBalance = (db: Db, c: Company, d: ReturnType<typeof chosen>) => single(db, "balance_sheet", { p_company: c.id, p_date: d.to, p_date2: d.before?.to ?? null }, balanceSheet);
export const loadFigures = (db: Db, company: string, id: string) => single(db, "vat_return_figures", { p_company: company, p_return: id }, vatFigures);
