import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { AllocateForm, DocumentEditor, DraftDocumentActions, RefundForm, VoidForm, WriteOffForm } from "@/components/trade-forms";
import { Attachments } from "@/components/attachments";
import { RecordNav } from "@/components/record-nav";
import { Allocations, State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar, H2, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate, ukTime } from "@/lib/format";
import { getItems, getTerms } from "@/lib/lists";
import { getAccounts, one, report, type Query } from "@/lib/ledger";
import { formatPence, formatPercent } from "@/lib/money";
import { DOCS, docTypeOf, DOCUMENT_COLUMNS, documentRow } from "@/lib/schemas";
import { allocations, chooseContacts, openItems, vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "Document" };
const step = z.object({ id: z.number(), occurred_at: z.string(), actor_name: z.string(), action: z.string(), status: z.string().nullable(), reason: z.string().nullable() }), STEPS: Record<string, string> = { draft: "Saved as a draft", submitted: "Sent for approval", rejected: "Rejected", approved: "Approved", void: "Voided" };
export default async function DocumentPage({ params, searchParams }: { params: Promise<{ company: string; list: string; document: string }>; searchParams: Query }) {
  const p = await params, type = docTypeOf(p.list); if (!type) notFound(); const { company: c, role, user, db } = await requireCompany(p.company, `${p.list}/${p.document}`), D = DOCS[type]; if (!z.uuid().safeParse(p.document).success) notFound();
  const { data, error } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", c.id).eq("id", p.document).eq("type", type).maybeSingle(); if (error) throw new Error("The document could not be loaded."); if (!data) notFound(); const d = documentRow.parse(data);
  const edits = role !== "readonly", books = role === "owner" || role === "accountant", draft = d.status === "draft" || d.status === "rejected", editing = draft && edits, live = d.status === "approved", target = type === "invoice" || type === "bill", credit = type === "sales_credit" || type === "supplier_credit";
  const [accounts, history, links, items, contacts, vat, contact, products, terms] = await Promise.all([getAccounts(db, c.id), report(db, "list_document_history", { p_document: d.id }, step), allocations(db, c.id, d.id), live && d.contact_id ? openItems(db, c.id, d.contact_id) : [], editing ? chooseContacts(db, c.id, D.side, d.contact_id) : [], editing ? vatCodes(db, c.id) : [], d.contact_id ? db.from("contacts").select("name").eq("company_id", c.id).eq("id", d.contact_id).maybeSingle() : null, editing ? getItems(db, c.id) : [], editing ? getTerms(db, c.id) : []]);
  const left = items.find((x) => x.id === d.id)?.remaining ?? 0, mine = [d.created_by, d.updated_by, d.submitted_by].includes(user.id), by = new Map(accounts.map((a) => [a.id, a])), banks = accounts.filter((a) => a.is_bank && a.is_active), name = d.snapshot?.contact?.name ?? (contact?.data?.name as string | undefined), base = `/c/${c.id}`, linked = links.some((x) => !x.removed_on), late = d.due_date < today();
  const state = !live ? d.status : type === "expense" ? "paid" : target ? (left === 0 ? "paid" : late ? "overdue" : left < d.total ? "part_paid" : "unpaid") : left === 0 ? "used" : left < d.total ? "part_used" : "unused", title = d.number ? `${D.name} ${d.number}` : `Draft ${D.name.toLowerCase()}`;
  const facts: [string, React.ReactNode][] = [[D.side === "sales" ? "Customer" : "Supplier", d.contact_id ? <Link className="text-brand underline" href={`${base}/contacts/${d.contact_id}`}>{name}</Link> : null], ["Date", ukDate(d.doc_date)], ["Due", target ? ukDate(d.due_date) : null], ["Tax point", d.tax_point !== d.doc_date ? ukDate(d.tax_point) : null], [D.reference, d.reference], ["Paid from", d.bank_account_id ? by.get(d.bank_account_id)?.name : null], ["Corrects", d.original_id ? <Link className="text-brand underline" href={`${base}/${type === "sales_credit" ? "invoices" : "bills"}/${d.original_id}`}>{d.snapshot?.original_number ?? "Original"}</Link> : null], ["Posted on", d.is_opening ? ukDate(d.posting_date) : null], ["Notes", d.notes]];
  return (
    <>
      <RecordNav db={db} company={c.id} kind="document" id={d.id} list={p.list} all={`All ${D.plural.toLowerCase()}`} />
      {one((await searchParams).files) === "failed" && <Alert tone="bad">This was saved, but one or more files could not be attached. Try them again under Attachments.</Alert>}
      <Bar title={<>{title} <State state={state} /></>}>{type === "invoice" || type === "sales_credit" ? d.number && !d.is_opening && <Button asChild variant="outline"><Link href={`${base}/${p.list}/${d.id}/print`}>Print or save as PDF</Link></Button> : null}{live && edits && target && <><Button asChild variant="outline"><Link href={`${base}/${type === "invoice" ? "credit-notes" : "supplier-credits"}/new?original=${d.id}`}>Credit note</Link></Button>{left > 0 && <Button asChild><Link href={`${base}/${type === "invoice" ? "money-in" : "money-out"}/new?contact=${d.contact_id}&document=${d.id}`}>Record payment</Link></Button>}</>}</Bar>
      {d.status === "rejected" && <Alert tone="bad">Rejected: {d.decision_reason}</Alert>}{d.status === "void" && <Alert tone="bad">Void from {ukDate(d.void_date!)}: {d.decision_reason}. <Link className="underline" href={`${base}/journals/${d.void_journal_id}`}>See the reversing journal</Link></Alert>}{d.status === "submitted" && mine && c.separate_approver && <Alert>You prepared this, so a different owner or accountant must approve it.</Alert>}
      {editing ? <DocumentEditor key={d.version} company={c.id} type={type} accounts={accounts} contacts={contacts} vat={vat} items={products} terms={terms} doc={d} today={today()} canExceed={books} /> : <>
        <dl className="mb-4 grid gap-3 sm:grid-cols-4">{facts.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt className="text-sm text-soft">{k}</dt><dd className="whitespace-pre-line break-words">{v}</dd></div>)}</dl>
        <Table head={["Description", "Account", ">Quantity", ">Price", ...(d.lines.some((l) => l.discount_bp) ? [">Discount"] : []), "VAT", ">Net", ">VAT"]}>{d.lines.map((l, i) => { const a = by.get(l.account_id); return <tr key={i}><td>{l.description}</td><td>{a?.code} {a?.name}</td><td className={num}>{l.quantity}</td><td className={num}>{formatPence(l.unit_price)}</td>{d.lines.some((x) => x.discount_bp) && <td className={num}>{l.discount_bp ? `${formatPercent(l.discount_bp)}%` : ""}</td>}<td>{l.vat_name}</td><td className={num}>{formatPence(l.net)}</td><td className={num}>{formatPence(l.vat)}</td></tr>; })}</Table>
        <dl className="ml-auto mt-3 max-w-xs">{([["Discount", d.discount_bp ? `${formatPercent(d.discount_bp)}%, included above` : null], [d.includes_vat ? "Net (prices include VAT)" : "Net", formatPence(d.net)], ["VAT", formatPence(d.vat)], ["Total", formatPence(d.total)], [target ? "Still to pay" : "Not used yet", live && type !== "expense" ? formatPence(left) : null]] as const).filter(([, v]) => v !== null).map(([k, v]) => <div key={k} className={`flex justify-between gap-4 px-3 py-1 ${k === "Total" ? "border-t-2 border-ink font-semibold" : ""}`}><dt>{k}</dt><dd>{v}</dd></div>)}</dl></>}
      {links.length > 0 && <><H2>{target ? "Payments and credits" : "Used for"}</H2><Allocations company={c.id} rows={links} remove={edits} /></>}
      {!live && d.status !== "void" && edits && <div className="mt-6"><DraftDocumentActions key={d.version} company={c.id} doc={d} mine={mine} approver={books} /></div>}
      {live && <div className="mt-6 flex flex-wrap items-start gap-2.5">{credit && left > 0 && edits && <AllocateForm key={`a${left}`} company={c.id} kind="document" id={d.id} available={left} items={items.filter((x) => x.type === (type === "sales_credit" ? "invoice" : "bill"))} />}{credit && left > 0 && books && <RefundForm key={`r${left}`} company={c.id} kind="document" id={d.id} side={D.side} available={left} banks={banks} from={d.posting_date} today={today()} />}{type === "invoice" && left > 0 && books && <WriteOffForm key={`w${left}`} company={c.id} doc={d} remaining={left} today={today()} />}{books && !linked && <VoidForm company={c.id} doc={d} />}<Button asChild variant="link" className="self-center"><Link href={`${base}/journals/${d.journal_id}`}>See the journal</Link></Button></div>}
      <Attachments db={db} company={c.id} kind="document" record={d.id} role={role} user={user.id} />
      <H2>History</H2><Table head={["When", "Who", "What"]}>{history.map((h) => <tr key={h.id}><td className="whitespace-nowrap">{ukTime(h.occurred_at)}</td><td>{h.actor_name}</td><td>{h.status ? STEPS[h.status] ?? h.status : "Edited"}{h.reason && <span className="text-soft">: {h.reason}</span>}</td></tr>)}</Table>
    </>
  );
}
