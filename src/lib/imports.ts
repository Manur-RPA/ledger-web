/* Reads lists of customers, suppliers, unpaid invoices and account balances from CSV files, as exported by QuickBooks and others. Only the layout is read here. The database decides what is saved. */
import { parseCsv, readAmount, readDate } from "@/lib/csv";
import { table } from "@/lib/quickbooks";

export type ContactImport = { name: string; email: string; phone: string; address: string; vat_number: string; terms_days: string };
export type OpeningItemImport = { contact: string; reference: string; date: string; due_date: string; amount: string };
export type BalanceImport = { account: string; code?: string; system?: string; debit: string; credit: string };
type Read<T> = { rows: T[]; problem?: string; skipped: string[] };
const NAME = /^((customer|supplier|vendor|contact|display|full)( full| display)?( name)?|name|company( name)?)$/i, TOTAL = /^(grand )?total\b/i;
const NAMES = [/^(customer|supplier|vendor|contact|display|full)( full| display)? name$/i, /^name$/i, /^(customer|supplier|vendor|contact)$/i, /^company( name)?$/i];

export function readContacts(text: string): Read<ContactImport> {
  const t = table(text, [NAME]); if (!t) return { rows: [], skipped: [], problem: "This doesn't look like a list of customers or suppliers. It needs a column called Name." };
  const rows = t.data.map((r) => {
    const terms = t.at(r, /^(payment )?terms$/i, /^terms \(days\)$/i, /^payment terms days$/i), days = /receipt|immediate/i.test(terms) ? "0" : /\d{1,3}/.exec(terms)?.[0] ?? "";
    const address = [t.at(r, /^(billing |street |postal )?address( line)?( ?1)?$/i, /^(billing )?street( address)?$/i), t.at(r, /^(billing )?address( line)? ?2$/i), t.at(r, /^(billing )?(city|town)$/i), t.at(r, /^(billing )?(county|state|state\/province)$/i), t.at(r, /^(billing )?(post ?code|zip|zip code|postal code)$/i), t.at(r, /^(billing )?country$/i)].filter(Boolean).join("\n");
    return { name: t.at(r, ...NAMES), email: t.at(r, /^(main |primary )?e-?mail( address)?$/i).split(/[,;\s]+/)[0] ?? "", phone: t.at(r, /^(main |primary )?(phone|telephone|tel)( number)?s?$/i, /^mobile$/i), address, vat_number: t.at(r, /^vat (registration )?(no\.?|number|reg.*)$/i, /^tax (reg.*|id|number)$/i), terms_days: days };
  }).filter((r) => Object.values(r).some(Boolean) && !TOTAL.test(r.name));
  return { rows, skipped: [], ...(rows.length ? {} : { problem: "The file has no names in it." }) };
}
/** Dates are read the UK way, or as 2026-12-31. A date that fits neither is left for the person to see. */
const date = (v: string) => readDate(v, "dmy") ?? readDate(v, "ymd") ?? v;
export function readOpeningItems(text: string): Read<OpeningItemImport> {
  const AMOUNT = [/^(open|outstanding|remaining|unpaid) (balance|amount)$/i, /^amount (due|outstanding|still to pay)$/i, /^balance( due)?$/i, /^outstanding$/i, /^amount$/i, /^total$/i];
  const t = table(text, [NAME, /^((invoice|bill|transaction) )?date$/i, new RegExp(AMOUNT.map((x) => x.source).join("|"), "i")]); if (!t) return { rows: [], skipped: [], problem: "This doesn't look like a list of unpaid invoices or bills. It needs columns called Customer or Supplier, Number, Date and Amount still to pay." };
  const rows: OpeningItemImport[] = [], skipped: string[] = [];
  for (const r of t.data) {
    const contact = t.at(r, /^(customer|supplier|vendor|contact)( full| display)?( name)?$/i, ...NAMES), raw = t.at(r, ...AMOUNT), when = t.at(r, /^((invoice|bill|transaction) )?date$/i), type = t.at(r, /^(transaction )?type$/i); if ((!raw && !when) || TOTAL.test(contact) || TOTAL.test(r[0] ?? "")) continue;
    const reference = t.at(r, /^((invoice|bill|document) )?(no\.?|num|number|#)$/i, /^ref(erence)?( no\.?| number)?$/i); let n = raw ? readAmount(raw) : null;
    if (/payment|journal|deposit|cheque|expense/i.test(type)) { skipped.push([type, reference, contact].filter(Boolean).join(" ")); continue; } if (n && /credit/i.test(type)) n = -Math.abs(n);
    const due = t.at(r, /^due( date)?$/i); rows.push({ contact, reference, date: date(when), due_date: due && date(due), amount: n === null ? raw || "none" : String(n) });
  }
  return { rows, skipped, ...(rows.length ? {} : { problem: "The file has no unpaid invoices or bills in it." }) };
}
/** Accounts that every ledger here already has, under the names other software gives them. */
const OURS: [RegExp, string][] = [[/^(trade )?debtors( control( account)?)?$|^accounts receivable( \(a\/r\))?$/i, "trade_debtors"], [/^(trade )?creditors( control( account)?)?$|^accounts payable( \(a\/p\))?$/i, "trade_creditors"], [/^vat( (liability|control|payable))( account)?$/i, "vat_control"], [/^retained earnings$|^profit and loss( account)?$/i, "retained_earnings"]];
export function readBalances(text: string): Read<BalanceImport> {
  const all = parseCsv(text), h = all.slice(0, 15).findIndex((r) => r.some((c) => /^debit/i.test(c)) && r.some((c) => /^credit/i.test(c))); if (h < 0) return { rows: [], skipped: [], problem: "This doesn't look like a trial balance. It needs columns called Account, Debit and Credit." };
  const head = all[h]!, find = (x: RegExp) => head.findIndex((c) => x.test(c)), dr = find(/^debit/i), cr = find(/^credit/i), no = find(/^(account )?(code|no\.?|number)$/i), named = find(/^(account( name)?|name|description)$/i), at = named >= 0 ? named : [0, 1].find((i) => i !== no && i !== dr && i !== cr) ?? 0, rows: BalanceImport[] = [];
  for (const r of all.slice(h + 1)) {
    const cell = (r[at] ?? "").replace(/\s+/g, " ").trim(); if ((!r[dr] && !r[cr]) || TOTAL.test(cell) || (!cell && !r[no])) continue;
    const front = /^(\d{3,8})\s*[-·:]?\s+(.+)$/.exec(cell), code = (no >= 0 ? r[no]?.trim() : "") || front?.[1], account = (front?.[2] ?? cell).split(":").map((x) => x.trim()).filter(Boolean).join(":"), d = readAmount(r[dr] ?? ""), c = readAmount(r[cr] ?? ""), system = OURS.find(([x]) => x.test(account.split(":").at(-1) ?? ""))?.[1];
    // A minus on one side belongs on the other.
    const debit = d === null || c === null ? "?" : String(Math.max(d, 0) + Math.max(-c, 0)), credit = d === null || c === null ? "?" : String(Math.max(c, 0) + Math.max(-d, 0)); rows.push({ account: account || code!, ...(code ? { code } : {}), ...(system ? { system } : {}), debit, credit });
  }
  return { rows, skipped: [], ...(rows.length ? {} : { problem: "The file has no balances in it." }) };
}
