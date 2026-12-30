import type { Metadata } from "next";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { z } from "zod";
import { JournalEditor } from "@/components/ledger-forms";
import { BringInForm } from "@/components/import-forms";
import { OpeningItemForm } from "@/components/trade-forms";
import { Alert, H1, H2, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { getAccounts, report, yearStart } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { DOCS, docTypeSchema, journalListRow, sideSchema } from "@/lib/schemas";
import { progressRow } from "@/lib/trade";

export const metadata: Metadata = { title: "Opening balances" };
const totals = z.object({ journal_id: z.uuid(), opening_date: z.string() });
export default async function Opening({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "journals/opening"), base = `/c/${c.id}/journals`; if (role !== "owner" && role !== "accountant") notFound();
  const [draft, posted, found] = await Promise.all([db.from("journal_drafts").select("id").eq("company_id", c.id).eq("kind", "opening").in("status", ["draft", "submitted", "rejected"]).maybeSingle(), db.from("opening_balances").select("journal_id,opening_date").eq("company_id", c.id), report(db, "list_journals", { p_company: c.id, p_search: "Opening balances", p_limit: 200 }, journalListRow)]);
  if (draft.error || posted.error) throw new Error("Opening balances could not be loaded."); if (draft.data) redirect(`${base}/drafts/${draft.data.id}`);
  const live = z.array(totals).parse(posted.data).find((x) => found.some((j) => j.id === x.journal_id && !j.reversed_by_number));
  if (live) {
    const [progress, contacts, docs, pays] = await Promise.all([report(db, "opening_progress", { p_company: c.id }, progressRow), db.from("contacts").select("id,name,is_customer,is_supplier,is_active").eq("company_id", c.id).order("name"), db.from("documents").select("id,type,number,reference,total,status").eq("company_id", c.id).eq("is_opening", "true").order("number"), db.from("payments").select("id,side,number,reference,amount,reversed_on").eq("company_id", c.id).eq("is_opening", "true").order("number")]); if (contacts.error || docs.error || pays.error) throw new Error("Opening items could not be loaded.");
    const people = z.array(z.object({ id: z.uuid(), name: z.string(), is_customer: z.boolean(), is_supplier: z.boolean(), is_active: z.boolean() })).parse(contacts.data).filter((x) => x.is_active), items = [...z.array(z.object({ id: z.uuid(), type: docTypeSchema, number: z.string(), reference: z.string().nullable(), total: z.number(), status: z.string() })).parse(docs.data).map((d) => ({ id: d.id, href: `/c/${c.id}/${DOCS[d.type].slug}/${d.id}`, number: d.number, what: DOCS[d.type].name, reference: d.reference, amount: d.total, off: d.status === "void" })), ...z.array(z.object({ id: z.uuid(), side: sideSchema, number: z.string(), reference: z.string().nullable(), amount: z.number(), reversed_on: z.string().nullable() })).parse(pays.data).map((p) => ({ id: p.id, href: `/c/${c.id}/payments/${p.id}`, number: p.number, what: p.side === "sales" ? "Customer advance" : "Supplier prepayment", reference: p.reference, amount: p.amount, off: !!p.reversed_on }))].sort((a, b) => a.number.localeCompare(b.number)), done = progress.every((x) => !x.difference);
    return <><H1>Opening balances</H1><p>Posted on {ukDate(live.opening_date)}. <Link className="text-brand underline" href={`${base}/${live.journal_id}`}>Open the journal</Link> to see them.</p><H2>Unpaid items from your old system</H2><p className="mb-3 max-w-2xl text-soft">Enter each unpaid invoice, bill and advance until every difference is zero. Debits are positive and credits are negative. VAT isn&apos;t recorded, because your old system already reported it.</p>{done ? <Alert tone="good">Everything is entered.</Alert> : null}
      <Table head={["Total from your old system", ">Expected", ">Entered", ">Difference"]}>{progress.map((x) => <tr key={x.account}><td>{x.name}</td><td className={num}>{formatPence(x.expected)}</td><td className={num}>{formatPence(x.entered)}</td><td className={`${num} ${x.difference ? "text-bad" : "text-good"}`}>{formatPence(x.difference)}</td></tr>)}</Table>
      <H2>Enter an item</H2>{people.length ? <OpeningItemForm company={c.id} contacts={people} date={live.opening_date} /> : <p>Add your <Link className="text-brand underline" href={`/c/${c.id}/contacts/new?side=sales`}>customers</Link> and <Link className="text-brand underline" href={`/c/${c.id}/contacts/new?side=purchases`}>suppliers</Link> first.</p>}
      {people.length > 0 && !done && <><H2>Or import them from a file</H2><div className="grid gap-8"><BringInForm company={c.id} kind="invoices" /><BringInForm company={c.id} kind="bills" /></div></>}
      {items.length > 0 && <><H2>Entered so far</H2><Table head={["Number", "What", "Old number", ">Amount"]}>{items.map((x) => <tr key={x.id} className={x.off ? "text-soft line-through" : ""}><td><Link className="whitespace-nowrap text-brand underline" href={x.href}>{x.number}</Link></td><td>{x.what}</td><td>{x.reference}</td><td className={num}>{formatPence(x.amount)}</td></tr>)}</Table></>}</>;
  }
  const day = new Date(`${yearStart(c, today())}T00:00:00Z`); day.setUTCDate(day.getUTCDate() - 1);
  return <><H1>Opening balances</H1><Alert>Copy the trial balance from your old software for the last day before you start here. Include the totals for trade debtors and trade creditors. Debits and credits must be equal.</Alert><H2>Import it from a file</H2><p className="mb-3 max-w-2xl text-soft">This makes a draft. You check it and post it yourself.</p><BringInForm company={c.id} kind="balances" date={day.toISOString().slice(0, 10)} /><H2>Or type it in</H2><JournalEditor company={c.id} accounts={await getAccounts(db, c.id)} kind="opening" date={day.toISOString().slice(0, 10)} /></>;
}
