import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { QuoteActions, QuoteEditor } from "@/components/plan-forms";
import { Emails } from "@/components/emails";
import { RecordNav } from "@/components/record-nav";
import { State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar, H2, num, Table } from "@/components/ui/misc";
import { today, ukDate, ukTime } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence, formatPercent } from "@/lib/money";
import { editorLists, requireQuote } from "@/lib/plans";

export const metadata: Metadata = { title: "Quote" };
const step = z.object({ id: z.number(), occurred_at: z.string(), actor_name: z.string(), action: z.string(), status: z.string().nullable(), reason: z.string().nullable() }), STEPS: Record<string, string> = { draft: "Saved as a draft", sent: "Marked as sent", accepted: "Accepted", declined: "Declined" };
export default async function QuotePage({ params }: { params: Promise<{ company: string; quote: string }> }) {
  const { company: c, role, db, quote: q } = await requireQuote(await params, ""), edits = role !== "readonly", editing = edits && q.status === "draft";
  const [history, lists, contact, invoice] = await Promise.all([report(db, "list_quote_history", { p_quote: q.id }, step), editing ? editorLists(db, c.id, "sales", q.contact_id) : null, db.from("contacts").select("name").eq("company_id", c.id).eq("id", q.contact_id).maybeSingle(), q.invoice_id ? db.from("documents").select("id,number,status").eq("company_id", c.id).eq("id", q.invoice_id).maybeSingle() : null]);
  const inv = invoice?.data, free = !inv || inv.status === "void", late = q.status === "sent" && q.expires_on < today(), base = `/c/${c.id}`, name = q.snapshot?.contact.name ?? String(contact.data?.name ?? ""), off = q.lines.some((l) => l.discount_bp);
  const facts: [string, React.ReactNode][] = [["Customer", <Link key="c" className="text-brand underline" href={`${base}/contacts/${q.contact_id}`}>{name}</Link>], ["Date", ukDate(q.quote_date)], ["Valid until", ukDate(q.expires_on)], ["Customer's reference", q.reference], ["Notes", q.notes]];
  return <><RecordNav db={db} company={c.id} kind="quote" id={q.id} list="quotes" all="All quotes" />
    <Bar title={<>Quote {q.number} <State state={!free ? "invoiced" : late ? "expired" : q.status} /></>}>{q.snapshot && <><Button asChild variant="outline"><a href={`${base}/quotes/${q.id}/pdf`} download>Download PDF</a></Button><Button asChild variant="outline"><Link href={`${base}/quotes/${q.id}/print`}>Print</Link></Button></>}{inv && !free && <Button asChild><Link href={`${base}/invoices/${inv.id}`}>Open invoice {inv.number ? String(inv.number) : "draft"}</Link></Button>}</Bar>
    {q.status === "declined" && <Alert tone="bad">The customer declined{q.decision_note ? `: ${q.decision_note}` : "."}</Alert>}{late && free && <Alert>This passed its last valid date. Check the price before you make an invoice.</Alert>}
    {editing && lists ? <QuoteEditor key={q.version} {...lists} quote={q} /> : <><dl className="mb-4 grid gap-3 sm:grid-cols-4">{facts.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt className="text-sm text-soft">{k}</dt><dd className="whitespace-pre-line break-words">{v}</dd></div>)}</dl>
      <Table head={["Description", ">Quantity", ">Price", ...(off ? [">Discount"] : []), "VAT", ">Net", ">VAT"]}>{q.lines.map((l, i) => <tr key={i}><td>{l.description}</td><td className={num}>{l.quantity}</td><td className={num}>{formatPence(l.unit_price)}</td>{off && <td className={num}>{l.discount_bp ? `${formatPercent(l.discount_bp)}%` : ""}</td>}<td>{l.vat_name}</td><td className={num}>{formatPence(l.net)}</td><td className={num}>{formatPence(l.vat)}</td></tr>)}</Table>
      <dl className="ml-auto mt-3 max-w-xs">{([["Discount", q.discount_bp ? `${formatPercent(q.discount_bp)}%, included above` : null], ["Net", formatPence(q.net)], ["VAT", formatPence(q.vat)], ["Total", formatPence(q.total)]] as const).filter(([, v]) => v !== null).map(([k, v]) => <div key={k} className={`flex justify-between gap-4 px-3 py-1 ${k === "Total" ? "total-rule font-semibold" : ""}`}><dt>{k}</dt><dd>{v}</dd></div>)}</dl></>}
    {edits && <div className="mt-6"><QuoteActions key={q.version} company={c.id} quote={q} today={today()} free={free} /></div>}
    {q.snapshot && <Emails db={db} company={c.id} record={q.id} contact={q.contact_id} edits={edits} kinds={q.status === "declined" ? [] : ["quote"]} />}
    <H2>History</H2><Table head={["When", "Who", "What"]}>{history.map((h) => <tr key={h.id}><td className="whitespace-nowrap">{ukTime(h.occurred_at)}</td><td>{h.actor_name}</td><td>{h.action === "quote_to_invoice" ? "Made an invoice" : h.status ? STEPS[h.status] ?? h.status : "Edited"}{h.reason && <span className="text-soft">: {h.reason}</span>}</td></tr>)}</Table></>;
}
