import "server-only";
import { z } from "zod";
import { report, type Db } from "@/lib/ledger";
import { itemListRow, methodRow, termRow } from "@/lib/schemas";

export async function getTerms(db: Db, company: string) { const { data, error } = await db.from("payment_terms").select("id,name,days,is_default,is_active").eq("company_id", company).order("days"); if (error) throw new Error("The payment terms could not be loaded."); return z.array(termRow).parse(data); }
export async function getMethods(db: Db, company: string) { const { data, error } = await db.from("payment_methods").select("id,name,is_active").eq("company_id", company).order("name"); if (error) throw new Error("The payment methods could not be loaded."); return z.array(methodRow).parse(data); }
/** Everything that can be picked on an invoice or bill. */
export const getItems = (db: Db, company: string) => report(db, "list_items", { p_company: company, p_all: false, p_limit: 2000 }, itemListRow);
