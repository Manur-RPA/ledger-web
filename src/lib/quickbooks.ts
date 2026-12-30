/* Reads the lists QuickBooks Online exports as CSV: the chart of accounts, and products and services. Only the layout is read here. The database decides what is saved. */
import { parseCsv, readAmount } from "@/lib/csv";
import type { Subtype } from "@/lib/schemas";

export type AccountImport = { path: string; code: string; subtype: Subtype | ""; is_bank: boolean; system?: string };
export type ItemImport = { name: string; code: string; sales_description: string; purchase_description: string; sales_price: number | null; purchase_price: number | null; sales_account: string; purchase_account: string };
type Read<T> = { rows: T[]; problem?: string; skipped: string[] };

const TYPES: Record<string, [Subtype, boolean?]> = {
  "cash at bank and in hand": ["current_asset", true], bank: ["current_asset", true], debtors: ["current_asset"], "accounts receivable (a/r)": ["current_asset"], "current assets": ["current_asset"], "other current assets": ["current_asset"],
  "tangible assets": ["fixed_asset"], "intangible assets": ["fixed_asset"], "fixed assets": ["fixed_asset"], "non-current assets": ["fixed_asset"], "other assets": ["fixed_asset"], investments: ["fixed_asset"],
  creditors: ["current_liability"], "accounts payable (a/p)": ["current_liability"], "credit card": ["current_liability", true], "current liabilities": ["current_liability"], "other current liabilities": ["current_liability"],
  "non-current liabilities": ["long_term_liability"], "long-term liabilities": ["long_term_liability"], "long term liabilities": ["long_term_liability"], equity: ["equity"], income: ["income"], "other income": ["other_income"], "cost of sales": ["cost_of_sales"], "cost of goods sold": ["cost_of_sales"], expenses: ["operating_expense"], expense: ["operating_expense"], "other expense": ["other_expense"], "other expenses": ["other_expense"],
};
/** The ledger needs exactly one of each of these, so the old system's account joins ours. */
function system(name: string, type: string, detail: string): string | undefined {
  const leaf = name.split(":").at(-1)!.trim();
  if (/^(trade debtors|debtors|accounts receivable)/i.test(leaf) && /^(debtors|accounts receivable)/i.test(type)) return "trade_debtors";
  if (/^(trade creditors|creditors|accounts payable)/i.test(leaf) && /^(creditors|accounts payable)/i.test(type)) return "trade_creditors";
  if (/^vat (liability|control|payable)$/i.test(leaf) && /liabilit/i.test(type)) return "vat_control"; if (/^retained earnings$/i.test(detail)) return "retained_earnings"; if (/^bad debts?$/i.test(leaf) && /^expenses?$/i.test(type)) return "bad_debts"; return undefined;
}
export function table(text: string, need: RegExp[]): { data: string[][]; at: (r: string[], ...names: RegExp[]) => string } | null {
  const rows = parseCsv(text), h = rows.slice(0, 10).findIndex((r) => need.every((n) => r.some((c) => n.test(c)))); if (h < 0) return null; const head = rows[h]!;
  return { data: rows.slice(h + 1), at: (r, ...names) => { for (const n of names) { const i = head.findIndex((c) => n.test(c)); if (i >= 0) return (r[i] ?? "").replace(/\s+/g, " ").trim(); } return ""; } };
}
/** "Creditors : Loans" and "Creditors:Loans" are the same place. */
const tidy = (v: string) => v.split(":").map((x) => x.trim()).filter(Boolean).join(":");
export function readAccounts(text: string): Read<AccountImport> {
  const t = table(text, [/^(account|full) name$/i, /^(account )?type$/i]); if (!t) return { rows: [], skipped: [], problem: "This doesn't look like a chart of accounts. It needs columns called Account name and Account type." };
  const skipped: string[] = [], rows: AccountImport[] = [];
  for (const r of t.data) {
    const path = tidy(t.at(r, /^(account|full) name$/i)), type = t.at(r, /^(account )?type$/i), detail = t.at(r, /^detail type$/i), kind = TYPES[type.toLowerCase()]; if (!path && !type) continue;
    if (/^unapplied cash/i.test(detail)) { skipped.push(path); continue; } const sys = system(path, type, detail);
    rows.push({ path, code: t.at(r, /^account (number|no\.?|#)$/i, /^(number|code)$/i), subtype: kind?.[0] ?? "", is_bank: !!kind?.[1], ...(sys ? { system: sys } : {}) });
  }
  return { rows, skipped, ...(rows.length ? {} : { problem: "The file has no accounts in it." }) };
}
export function readItems(text: string): Read<ItemImport> {
  const t = table(text, [/^product\/service name$|^(item )?name$/i]); if (!t) return { rows: [], skipped: [], problem: "This doesn't look like a products and services list. It needs a column called Product/Service Name." };
  const price = (v: string) => { const n = readAmount(v); return v && n !== null && n >= 0 ? n : null; };
  const rows = t.data.map((r) => ({ name: t.at(r, /^product\/service name$|^(item )?name$/i), code: t.at(r, /code|^sku$/i), sales_description: t.at(r, /^sales description$/i, /^description$/i), purchase_description: t.at(r, /^purchase description$/i), sales_price: price(t.at(r, /^(sales )?price/i)), purchase_price: price(t.at(r, /^(purchase )?cost$/i)), sales_account: tidy(t.at(r, /^income account$/i)), purchase_account: tidy(t.at(r, /^expense account$/i)) })).filter((r) => r.name);
  return { rows, skipped: [], ...(rows.length ? {} : { problem: "The file has no products or services in it." }) };
}
