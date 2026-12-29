import "server-only";
import { z } from "zod";
import { report, type Db } from "@/lib/ledger";
import { allocationRow, contactListRow, openItemRow, vatCodeRow, type Side } from "@/lib/schemas";

/** The first 500 active customers or suppliers, by name, for choosing from a list. */
export const chooseContacts = async (db: Db, company: string, side: Side, keep?: string | null) => (await report(db, "list_contacts", { p_company: company, p_side: side, p_limit: 500 }, contactListRow)).filter((c) => c.is_active || c.id === keep);
export const vatCodes = (db: Db, company: string) => report(db, "list_vat_codes", { p_company: company, p_date: null }, vatCodeRow);
export const openItems = (db: Db, company: string, contact: string) => report(db, "list_open_items", { p_company: company, p_contact: contact }, openItemRow);
export const allocations = (db: Db, company: string, item: string) => report(db, "list_allocations", { p_company: company, p_item: item }, allocationRow);
export const skipOf = (v: string | string[] | undefined) => { const n = z.coerce.number().int().min(0).max(1e6).safeParse(v ?? 0); return n.success ? n.data : 0; };
export const controlRow = z.object({ account: z.string(), code: z.string(), name: z.string(), ledger: z.number(), documents: z.number(), difference: z.number() });
export const progressRow = z.object({ account: z.string(), name: z.string(), expected: z.number(), entered: z.number(), difference: z.number() });
