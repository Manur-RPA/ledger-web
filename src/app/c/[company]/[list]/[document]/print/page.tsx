import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { num } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { formatPence, formatPercent, money } from "@/lib/money";
import { docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Print" };
/** What the customer receives. Names and addresses are the ones stored when it was approved. */
export default async function Print({ params }: { params: Promise<{ company: string; list: string; document: string }> }) {
  const p = await params, type = docTypeOf(p.list); if (type !== "invoice" && type !== "sales_credit") notFound(); const { company: c, db } = await requireCompany(p.company, `${p.list}/${p.document}/print`); if (!z.uuid().safeParse(p.document).success) notFound();
  const { data, error } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", p.document).eq("type", type).maybeSingle(); if (error) throw new Error("The document could not be loaded."); const d = data && documentRow.parse(data); if (!d?.snapshot || d.is_opening) notFound();
  const s = d.snapshot, vat = !!s.company.vat_number, rates = [...new Set(d.lines.map((l) => l.vat_name))].map((n) => { const l = d.lines.filter((x) => x.vat_name === n); return { n, net: l.reduce((t, x) => t + x.net, 0), vat: l.reduce((t, x) => t + x.vat, 0) }; }), off = d.lines.some((l) => l.discount_bp), facts: [string, string | null | undefined][] = [["Number", d.number], ["Date", ukDate(d.doc_date)], ["Tax point", vat ? ukDate(d.tax_point) : null], ["Terms", type === "invoice" && d.due_date !== d.doc_date ? `${Math.round((Date.parse(d.due_date) - Date.parse(d.doc_date)) / 86_400_000)} days` : null], ["Due", type === "invoice" ? ukDate(d.due_date) : null], ["Original invoice", s.original_number], ["Your reference", d.reference]];
  return (
    <>
      <div className="mb-6 flex gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><Link href={`/c/${c.id}/${p.list}/${d.id}`}>Back</Link></Button></div>
      <article className="rounded-md border border-line bg-white p-6 text-[#171b26] sm:p-10 print:border-0 print:p-0" style={{ colorScheme: "light", "--line": "#d9dde6", "--soft": "#5a6275", "--ink": "#171b26" } as React.CSSProperties}>
        {d.status === "void" && <p className="mb-4 text-2xl font-semibold text-[#a81e1e]">Void</p>}
        <div className="flex flex-wrap justify-between gap-6"><div><h1 className="text-2xl font-semibold">{type === "sales_credit" ? "Credit note" : vat ? "VAT invoice" : "Invoice"}</h1><dl className="mt-3 grid grid-cols-[auto_1fr] gap-x-4">{facts.filter(([, v]) => v).map(([k, v]) => <div key={k} className="contents"><dt className="text-soft">{k}</dt><dd>{v}</dd></div>)}</dl></div><address className="max-w-[280px] whitespace-pre-line not-italic"><strong className="font-semibold">{s.company.name}</strong>{s.company.address && `\n${s.company.address}`}{s.company.email && `\n${s.company.email}`}{vat && `\nVAT number ${s.company.vat_number}`}</address></div>
        <div className="mt-8 grid gap-6 sm:grid-cols-2"><div><h2 className="text-sm text-soft">{type === "sales_credit" ? "Credit to" : "Invoice to"}</h2><address className="whitespace-pre-line not-italic"><strong className="font-semibold">{s.contact?.name}</strong>{s.contact?.address && `\n${s.contact.address}`}{s.contact?.vat_number && `\nVAT number ${s.contact.vat_number}`}</address></div>{d.delivery_address && <div><h2 className="text-sm text-soft">Deliver to</h2><p className="whitespace-pre-line">{d.delivery_address}</p></div>}</div>
        <div className="mt-8 overflow-x-auto"><table className="w-full border-collapse [&_td]:border-t [&_td]:border-line [&_td]:py-2 [&_td]:pr-3 [&_td]:align-top [&_th]:pb-2 [&_th]:pr-3 [&_th]:text-left [&_th]:text-sm [&_th]:font-medium [&_th]:text-soft [&_tr>*:last-child]:pr-0"><thead><tr><th>Description</th><th className="!text-right">Quantity</th><th className="!text-right">Price</th>{off && <th className="!text-right">Discount</th>}{vat && <th>VAT rate</th>}<th className="!text-right">{vat ? "Amount before VAT" : "Amount"}</th></tr></thead><tbody>{d.lines.map((l, i) => <tr key={i} className="break-inside-avoid"><td>{l.description}</td><td className={num}>{l.quantity}</td><td className={num}>{formatPence(l.unit_price)}</td>{off && <td className={num}>{l.discount_bp ? `${formatPercent(l.discount_bp)}%` : ""}</td>}{vat && <td>{l.vat_name}</td>}<td className={num}>{formatPence(l.net)}</td></tr>)}</tbody></table></div>
        {d.discount_bp > 0 && <p className="mt-2 text-sm text-soft">Amounts are after a {formatPercent(d.discount_bp)}% discount.</p>}{d.includes_vat && vat && <p className="mt-2 text-sm text-soft">Prices include VAT.</p>}
        <div className="mt-6 flex flex-wrap items-start justify-between gap-6 break-inside-avoid">{vat ? <table className="text-sm [&_td]:pr-5 [&_th]:pr-5 [&_th]:text-left [&_th]:font-medium [&_th]:text-soft"><thead><tr><th>VAT rate</th><th className="!text-right">Before VAT</th><th className="!text-right">VAT</th></tr></thead><tbody>{rates.map((r) => <tr key={r.n}><td>{r.n}</td><td className={num}>{formatPence(r.net)}</td><td className={num}>{formatPence(r.vat)}</td></tr>)}</tbody></table> : <span />}<dl className="w-full max-w-[260px]">{vat && <><div className="flex justify-between py-1"><dt>Total before VAT</dt><dd>{money(d.net)}</dd></div><div className="flex justify-between py-1"><dt>Total VAT</dt><dd>{money(d.vat)}</dd></div></>}<div className="flex justify-between border-t-2 border-ink py-1.5 text-lg font-semibold"><dt>{type === "sales_credit" ? "Total credit" : "Total to pay"}</dt><dd>{money(d.total)}</dd></div></dl></div>
        {type === "invoice" && s.company.payment_details && <div className="mt-8 break-inside-avoid"><h2 className="text-sm text-soft">How to pay</h2><p className="whitespace-pre-line">{s.company.payment_details}</p></div>}
        {d.notes && <p className="mt-8 whitespace-pre-line">{d.notes}</p>}
      </article>
    </>
  );
}
