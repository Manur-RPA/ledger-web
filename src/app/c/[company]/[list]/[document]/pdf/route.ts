import { notFound } from "next/navigation";
import { z } from "zod";
import { requireCompany } from "@/lib/auth";
import { documentSheet, fileName } from "@/lib/paper";
import { pdfResponse } from "@/lib/pdf";
import { docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";

export async function GET(_: Request, { params }: { params: Promise<{ company: string; list: string; document: string }> }) {
  const p = await params, type = docTypeOf(p.list); if (!type || !z.uuid().safeParse(p.document).success) notFound(); const { company: c, db } = await requireCompany(p.company, `${p.list}/${p.document}`);
  const { data, error } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", p.document).eq("type", type).maybeSingle(); if (error) throw new Error("The document could not be loaded."); const s = data && documentSheet(documentRow.parse(data)); if (!s) notFound(); return pdfResponse(s, fileName(s));
}
