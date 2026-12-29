import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { DocumentEditor, type DocStart } from "@/components/trade-forms";
import { Alert, H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getItems, getTerms } from "@/lib/lists";
import { getAccounts, one, type Query } from "@/lib/ledger";
import { money } from "@/lib/money";
import { DOCS, docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";
import { chooseContacts, vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "New document" };
export default async function NewDocument({ params, searchParams }: { params: Promise<{ company: string; list: string }>; searchParams: Query }) {
  const { company, list } = await params, type = docTypeOf(list); if (!type) notFound(); const { company: c, role, db } = await requireCompany(company, `${list}/new`), D = DOCS[type], q = await searchParams, original = z.uuid().safeParse(q.original); if (role === "readonly") notFound();
  let start: DocStart = { contact_id: one(q.contact) || null }, number = "";
  /* A credit note starts as a copy of the invoice or bill it corrects. */
  if (original.success && (type === "sales_credit" || type === "supplier_credit")) { const { data } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", original.data).eq("status", "approved").maybeSingle(); if (!data) notFound(); const o = documentRow.parse(data); if (o.type !== (type === "sales_credit" ? "invoice" : "bill")) notFound(); start = { contact_id: o.contact_id, original_id: o.id, includes_vat: o.includes_vat, discount_bp: o.discount_bp, ...(o.is_opening ? {} : { lines: o.lines }) }; number = o.number ?? ""; }
  const [items, terms, accounts, contacts, vat] = await Promise.all([getItems(db, c.id), getTerms(db, c.id), getAccounts(db, c.id), chooseContacts(db, c.id, D.side, start.contact_id), vatCodes(db, c.id)]), limit = c.document_approval_limit;
  return <><H1>New {D.name.toLowerCase()}</H1>{number && <Alert>This credits {number}. Remove or change lines to credit only part of it.</Alert>}{!contacts.length && type !== "expense" && <Alert><Link className="underline" href={`/c/${c.id}/contacts/new?side=${D.side}`}>Add a {D.side === "sales" ? "customer" : "supplier"}</Link> first.</Alert>}{limit !== null && <p className="mb-4 text-soft">{limit ? `Documents of ${money(limit)} or more` : "All documents"} wait for approval.</p>}<DocumentEditor company={c.id} type={type} accounts={accounts} contacts={contacts} vat={vat} items={items} terms={terms} start={start} today={today()} canExceed={role !== "bookkeeper"} /></>;
}
