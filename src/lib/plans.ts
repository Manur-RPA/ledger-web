import "server-only";
import { notFound } from "next/navigation";
import { z } from "zod";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getAccounts, type Db } from "@/lib/ledger";
import { getItems, getTerms } from "@/lib/lists";
import { QUOTE_COLUMNS, quoteRow, type Side } from "@/lib/schemas";
import { chooseContacts, vatCodes } from "@/lib/trade";

/** Everything the document editor can choose from. */
export async function editorLists(db: Db, company: string, side: Side, keep?: string | null) {
  const [items, terms, accounts, contacts, vat] = await Promise.all([getItems(db, company), getTerms(db, company), getAccounts(db, company), chooseContacts(db, company, side, keep), vatCodes(db, company)]);
  return { company, items, terms, accounts, contacts, vat, today: today() };
}
/** Loads a quote for a page, or shows "not found". */
export async function requireQuote(p: { company: string; quote: string }, page: string) {
  const x = await requireCompany(p.company, `quotes/${p.quote}${page}`); if (!z.uuid().safeParse(p.quote).success) notFound();
  const { data, error } = await x.db.from("quotes").select(QUOTE_COLUMNS).eq("company_id", x.company.id).eq("id", p.quote).maybeSingle(); if (error) throw new Error("The quote could not be loaded."); if (!data) notFound(); return { ...x, quote: quoteRow.parse(data) };
}
