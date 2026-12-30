import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Paper } from "@/components/paper";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { requireCompany } from "@/lib/auth";
import { documentSheet } from "@/lib/paper";
import { docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Print" };
/** What the customer receives. Names and addresses are the ones stored when it was approved. */
export default async function Print({ params }: { params: Promise<{ company: string; list: string; document: string }> }) {
  const p = await params, type = docTypeOf(p.list); if (type !== "invoice" && type !== "sales_credit") notFound(); const { company: c, db } = await requireCompany(p.company, `${p.list}/${p.document}/print`); if (!z.uuid().safeParse(p.document).success) notFound();
  const { data, error } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", p.document).eq("type", type).maybeSingle(); if (error) throw new Error("The document could not be loaded."); const s = data && documentSheet(documentRow.parse(data)); if (!s) notFound(); const back = `/c/${c.id}/${p.list}/${p.document}`;
  return <><div className="mb-6 flex flex-wrap gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><a href={`${back}/pdf`} download>Download PDF</a></Button><Button asChild variant="outline"><Link href={back}>Back</Link></Button></div><Paper {...s} /></>;
}
