import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Paper } from "@/components/paper";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Print" };
/** What the customer receives. Names and addresses are the ones stored when it was approved. */
export default async function Print({ params }: { params: Promise<{ company: string; list: string; document: string }> }) {
  const p = await params, type = docTypeOf(p.list); if (type !== "invoice" && type !== "sales_credit") notFound(); const { company: c, db } = await requireCompany(p.company, `${p.list}/${p.document}/print`); if (!z.uuid().safeParse(p.document).success) notFound();
  const { data, error } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", p.document).eq("type", type).maybeSingle(); if (error) throw new Error("The document could not be loaded."); const d = data && documentRow.parse(data); if (!d?.snapshot || d.is_opening) notFound();
  const s = d.snapshot, vat = !!s.company.vat_number, facts: [string, string | null | undefined][] = [["Number", d.number], ["Date", ukDate(d.doc_date)], ["Tax point", vat ? ukDate(d.tax_point) : null], ["Terms", type === "invoice" && d.due_date !== d.doc_date ? `${Math.round((Date.parse(d.due_date) - Date.parse(d.doc_date)) / 86_400_000)} days` : null], ["Due", type === "invoice" ? ukDate(d.due_date) : null], ["Original invoice", s.original_number], ["Your reference", d.reference]];
  return (
    <>
      <div className="mb-6 flex gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><Link href={`/c/${c.id}/${p.list}/${d.id}`}>Back</Link></Button></div>
      <Paper d={d} title={type === "sales_credit" ? "Credit note" : vat ? "VAT invoice" : "Invoice"} to={type === "sales_credit" ? "Credit to" : "Invoice to"} total={type === "sales_credit" ? "Total credit" : "Total to pay"} facts={facts} company={s.company} contact={s.contact} stamp={d.status === "void" ? "Void" : undefined} pay={type === "invoice" ? s.company.payment_details : null} />
    </>
  );
}
