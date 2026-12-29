import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Attachments } from "@/components/attachments";
import { RecordNav } from "@/components/record-nav";
import { Pager, State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Bar, Empty, H2, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { report, type Query } from "@/lib/ledger";
import { formatPence, money } from "@/lib/money";
import { CONTACT_COLUMNS, contactRow, DOCS, documentListRow, PAYMENT_KINDS, paymentListRow, type DocType } from "@/lib/schemas";
import { openItems, skipOf } from "@/lib/trade";

export const metadata: Metadata = { title: "Contact" };
const SIZE = 25;
export default async function ContactPage({ params, searchParams }: { params: Promise<{ company: string; contact: string }>; searchParams: Query }) {
  const p = await params, { company: c, role, user, db } = await requireCompany(p.company, `contacts/${p.contact}`); if (!z.uuid().safeParse(p.contact).success) notFound();
  const { data, error } = await db.from("contacts").select(CONTACT_COLUMNS).eq("company_id", c.id).eq("id", p.contact).maybeSingle(); if (error) throw new Error("The contact could not be loaded."); if (!data) notFound(); const k = contactRow.parse(data), skip = skipOf((await searchParams).skip), base = `/c/${c.id}`;
  const [items, docs, pays] = await Promise.all([openItems(db, c.id, k.id), report(db, "list_documents", { p_company: c.id, p_contact: k.id, p_offset: skip, p_limit: SIZE + 1 }, documentListRow), report(db, "list_payments", { p_company: c.id, p_contact: k.id, p_offset: skip, p_limit: SIZE + 1 }, paymentListRow)]), owed = (side: string) => items.filter((x) => x.side === side).reduce((t, x) => t + (x.type === "invoice" || x.type === "bill" ? x.remaining : -x.remaining), 0);
  const facts: [string, string | null][] = [["Owes you", k.is_customer ? money(owed("sales")) : null], ["You owe", k.is_supplier ? money(owed("purchases")) : null], ["Credit limit", k.credit_limit === null ? null : money(k.credit_limit)], ["Payment terms", k.terms_days ? `${k.terms_days} days` : "Due on receipt"], ["Email", k.email], ["Phone", k.phone], ["VAT number", k.vat_number], ["Address", k.address], ["Delivery address", k.delivery_address]];
  return <><RecordNav db={db} company={c.id} kind={k.is_customer ? "customer" : "supplier"} id={k.id} list={k.is_customer ? "customers" : "suppliers"} all={k.is_customer ? "All customers" : "All suppliers"} open="contacts" /><Bar title={<>{k.name} {!k.is_active && <Tag tone="bad">Off</Tag>}</>}>{(["sales", "purchases"] as const).filter((x) => (x === "sales" ? k.is_customer : k.is_supplier)).map((x) => <Button key={x} asChild variant="outline"><Link href={`${base}/contacts/${k.id}/statement?side=${x}`}>{k.is_customer && k.is_supplier ? (x === "sales" ? "Customer statement" : "Supplier statement") : "Statement"}</Link></Button>)}{role !== "readonly" && <><Button asChild variant="outline"><Link href={`${base}/contacts/${k.id}/edit`}>Edit</Link></Button>{k.is_active && k.is_customer && <><Button asChild variant="outline"><Link href={`${base}/money-in/new?contact=${k.id}`}>Money in</Link></Button><Button asChild><Link href={`${base}/invoices/new?contact=${k.id}`}>New invoice</Link></Button></>}{k.is_active && k.is_supplier && <><Button asChild variant="outline"><Link href={`${base}/money-out/new?contact=${k.id}`}>Money out</Link></Button><Button asChild><Link href={`${base}/bills/new?contact=${k.id}`}>New bill</Link></Button></>}</>}</Bar>
    <dl className="grid gap-3 sm:grid-cols-3">{facts.filter(([, v]) => v).map(([t, v]) => <div key={t}><dt className="text-sm text-soft">{t}</dt><dd className="whitespace-pre-line break-words">{v}</dd></div>)}</dl>
    <H2>Documents</H2>{docs.length ? <Table head={["Number", "Type", "Date", "Status", ">Total", ">Left"]}>{docs.slice(0, SIZE).map((d) => <tr key={d.id}><td><Link className="whitespace-nowrap text-brand underline" href={`${base}/${DOCS[d.type as DocType].slug}/${d.id}`}>{d.number ?? "Draft"}</Link></td><td>{DOCS[d.type].name}</td><td>{ukDate(d.doc_date)}</td><td><State state={d.state} /></td><td className={num}>{formatPence(d.total)}</td><td className={num}>{d.remaining ? formatPence(d.remaining) : ""}</td></tr>)}</Table> : <Empty>No documents.</Empty>}
    <H2>Payments</H2>{pays.length ? <Table head={["Number", "Type", "Date", ">Amount", ">Not allocated"]}>{pays.slice(0, SIZE).map((x) => <tr key={x.id}><td><Link className="whitespace-nowrap text-brand underline" href={`${base}/payments/${x.id}`}>{x.number}</Link></td><td>{PAYMENT_KINDS[x.kind]} {x.reversed_on && <Tag tone="bad">Reversed</Tag>}</td><td>{ukDate(x.payment_date)}</td><td className={num}>{formatPence(x.amount)}</td><td className={num}>{x.remaining ? formatPence(x.remaining) : ""}</td></tr>)}</Table> : <Empty>No payments.</Empty>}<Pager skip={skip} size={SIZE} more={docs.length > SIZE || pays.length > SIZE} params={{}} /><Attachments db={db} company={c.id} kind="contact" record={k.id} role={role} user={user.id} /></>;
}
