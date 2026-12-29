import "server-only";
import { notFound } from "next/navigation";
import { z } from "zod";
import { requireCompany } from "@/lib/auth";
import { report } from "@/lib/ledger";
import { bankAccountRow } from "@/lib/schemas";

/** Loads a bank account for a page, or shows "not found". */
export async function requireBank(p: { company: string; account: string }, page: string) {
  const x = await requireCompany(p.company, `bank/${p.account}${page}`), banks = await report(x.db, "list_bank_accounts", { p_company: x.company.id }, bankAccountRow), bank = banks.find((b) => b.id === p.account); if (!bank) notFound();
  return { ...x, bank, banks, base: `/c/${x.company.id}/bank/${bank.id}`, edits: x.role !== "readonly", books: x.role === "owner" || x.role === "accountant" };
}
export const reconciliationRow = z.object({ id: z.uuid(), number: z.number(), statement_date: z.string(), statement_balance: z.number(), ledger_balance: z.number(), outstanding: z.number(), completed_at: z.string(), completed_by: z.uuid(), undone_at: z.string().nullable(), undo_reason: z.string().nullable() });
export const RECONCILIATION_COLUMNS = Object.keys(reconciliationRow.shape).join(",");
export const positionRow = z.object({ ledger: z.number(), cleared: z.number(), waiting: z.number(), waiting_count: z.number(), outstanding: z.number(), reconciled_to: z.string().nullable(), last_balance: z.number().nullable() });
