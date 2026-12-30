import { z } from "zod";
import { parsePence, parsePercent, parseSigned } from "@/lib/money";

const stale = "Reload the page and try again.";
const line = z.object({ description: z.string().max(400), quantity: z.string().max(20), price: z.string().max(30), discount: z.string().max(10), account: z.string().max(40), vat: z.string().max(20), item: z.string().max(40).default("") });
const form = z.object({ contact_id: z.string().max(40), doc_date: z.string().max(10), tax_point: z.string().max(10), due_date: z.string().max(10), terms_days: z.string().max(4), reference: z.string().max(200), notes: z.string().max(2000), delivery_address: z.string().max(1000), bank_account_id: z.string().max(40), original_id: z.string().max(40), includes_vat: z.boolean(), discount: z.string().max(10), vat_adjustment: z.string().max(10), lines: z.array(line).max(100, "A document can have up to 100 lines.") });
/** Turns what was typed into whole pence and hundredths of a percent. The database does every calculation. */
export function readDetails(raw: string): { value: object } | { error: string } {
  let json: unknown; try { json = JSON.parse(raw); } catch { return { error: stale }; }
  const p = form.safeParse(json); if (!p.success) return { error: p.error.issues[0]?.message ?? stale };
  const { lines, discount, vat_adjustment, ...v } = p.data, dd = discount.trim() ? parsePercent(discount) : 0, adj = vat_adjustment.trim() ? parseSigned(vat_adjustment) : 0, out = [];
  if (dd === null) return { error: "Enter the discount as a percentage, such as 10 or 12.5." }; if (adj === null) return { error: "Enter the VAT adjustment in pounds, such as 0.01 or -0.01." };
  for (const [i, l] of lines.entries()) {
    if (![l.description, l.price, l.account].some((x) => x.trim())) continue;
    const price = parseSigned(l.price), off = l.discount.trim() ? parsePercent(l.discount) : 0;
    if (price === null) return { error: `Line ${i + 1}: enter a price such as 1,250.00.` }; if (off === null) return { error: `Line ${i + 1}: enter the discount as a percentage, such as 10.` };
    out.push({ description: l.description, quantity: l.quantity.trim(), unit_price: price, discount_bp: off, account_id: l.account, vat_code: l.vat, ...(l.item ? { item_id: l.item } : {}) });
  }
  return { value: { ...v, discount_bp: dd, vat_adjustment: adj, lines: out } };
}

export const journalLine = z.object({ account: z.string().max(40), note: z.string().max(400), debit: z.string().max(30), credit: z.string().max(30) });
/** The same for a journal's lines. Empty lines are left out. */
export function readJournalLines(typed: z.infer<typeof journalLine>[]): { value: object[] } | { error: string } {
  const lines = [];
  for (const [i, l] of typed.entries()) {
    const debit = l.debit.trim() ? parsePence(l.debit) : 0, credit = l.credit.trim() ? parsePence(l.credit) : 0;
    if (debit === null || credit === null) return { error: `Line ${i + 1}: enter a positive amount, such as 1,250.00.` };
    if (l.account || debit || credit) lines.push({ account_id: l.account, debit, credit, description: l.note });
  }
  return { value: lines };
}
