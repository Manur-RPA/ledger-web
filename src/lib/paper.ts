import { ukDate } from "@/lib/format";
import type { Doc, Quote } from "@/lib/schemas";

type Party = { name: string; address?: string | null; email?: string | null; vat_number?: string | null };
/** Everything on the page a customer receives. The screen, the PDF and the PDF in an email are all made from this, so they can't differ. */
export type Sheet = { d: Pick<Doc, "lines" | "discount_bp" | "includes_vat" | "net" | "vat" | "total" | "notes" | "delivery_address">; title: string; number: string; to: string; total: string; facts: [string, string | null | undefined][]; company: Party; contact?: Party | null; stamp?: string; pay?: string | null; small?: string };

/** Null when there is nothing to give a customer yet. Names and addresses are the ones stored when it was approved. */
export function documentSheet(d: Doc): Sheet | null {
  if (!d.snapshot || !d.number || d.is_opening || (d.type !== "invoice" && d.type !== "sales_credit")) return null;
  const s = d.snapshot, vat = !!s.company.vat_number, credit = d.type === "sales_credit";
  return { d, number: d.number, title: credit ? "Credit note" : vat ? "VAT invoice" : "Invoice", to: credit ? "Credit to" : "Invoice to", total: credit ? "Total credit" : "Total to pay", company: s.company, contact: s.contact, stamp: d.status === "void" ? "Void" : undefined, pay: credit ? null : s.company.payment_details,
    facts: [["Number", d.number], ["Date", ukDate(d.doc_date)], ["Tax point", vat ? ukDate(d.tax_point) : null], ["Terms", !credit && d.due_date !== d.doc_date ? `${Math.round((Date.parse(d.due_date) - Date.parse(d.doc_date)) / 86_400_000)} days` : null], ["Due", credit ? null : ukDate(d.due_date)], ["Original invoice", s.original_number], ["Your reference", d.reference]] };
}
export function quoteSheet(q: Quote): Sheet | null {
  if (!q.snapshot) return null;
  return { d: q, number: q.number, title: "Quote", to: "Quote for", total: "Total", company: q.snapshot.company, contact: q.snapshot.contact, small: "This is a quote, not a VAT invoice.", facts: [["Number", q.number], ["Date", ukDate(q.quote_date)], ["Valid until", ukDate(q.expires_on)], ["Your reference", q.reference]] };
}
/** The figures at the foot for each VAT rate. Adds up lines the database has already worked out. */
export const rates = (lines: Doc["lines"]) => [...new Set(lines.map((l) => l.vat_name))].map((name) => { const l = lines.filter((x) => x.vat_name === name); return { name, net: l.reduce((t, x) => t + x.net, 0), vat: l.reduce((t, x) => t + x.vat, 0) }; });
export const fileName = (s: Sheet) => `${s.number.replace(/[^A-Za-z0-9-]/g, "")}.pdf`;
