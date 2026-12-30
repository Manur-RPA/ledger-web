import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { RepeatEditor } from "@/components/plan-forms";
import type { DocStart } from "@/components/trade-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import type { Query } from "@/lib/ledger";
import { editorLists } from "@/lib/plans";
import { DOCUMENT_COLUMNS, documentRow, draftLine, repeatKind } from "@/lib/schemas";

export const metadata: Metadata = { title: "New repeating entry" };
export default async function NewRepeat({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "repeating/new"), q = await searchParams, parsed = repeatKind.safeParse(q.kind); if (!parsed.success) notFound(); const kind = parsed.data, books = role === "owner" || role === "accountant"; if (role === "readonly" || (kind === "journal" && !books)) notFound();
  const from = z.uuid().safeParse(q.from); let document: DocStart | undefined, journal, name;
  if (from.success && kind === "journal") { const [j, l] = await Promise.all([db.from("journals").select("description").eq("company_id", c.id).eq("id", from.data).eq("source_type", "manual").maybeSingle(), db.from("journal_lines").select("account_id,debit,credit,description").eq("company_id", c.id).eq("journal_id", from.data).order("line_no")]); if (!j.data || l.error) notFound(); name = String(j.data.description).slice(0, 120); journal = { description: String(j.data.description).slice(0, 250), lines: z.array(draftLine).parse(l.data) }; }
  else if (from.success) { const { data } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", from.data).eq("type", kind).maybeSingle(); if (!data) notFound(); const d = documentRow.parse(data); document = { contact_id: d.contact_id, includes_vat: d.includes_vat, discount_bp: d.discount_bp, delivery_address: d.delivery_address, notes: d.notes, lines: d.lines, ...(kind === "invoice" ? { reference: d.reference } : {}) }; name = d.lines[0]?.description.slice(0, 120); }
  const lists = await editorLists(db, c.id, kind === "bill" ? "purchases" : "sales", document?.contact_id);
  return <><H1>Repeat {kind === "invoice" ? "an" : "a"} {kind}</H1><RepeatEditor {...lists} kind={kind} document={document} journal={journal} name={name} /></>;
}
