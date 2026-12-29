import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { ReportBar } from "@/components/report-view";
import { H1, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { range, report, type Query } from "@/lib/ledger";
import { formatPence, money } from "@/lib/money";
import { single } from "@/lib/reports";
import { agesSchema, CONTACT_COLUMNS, contactRow, statementRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Statement" };
export default async function StatementPage({ params, searchParams }: { params: Promise<{ company: string; contact: string }>; searchParams: Query }) {
  const p = await params, { company: c, db } = await requireCompany(p.company, `contacts/${p.contact}/statement`), q = await searchParams; if (!z.uuid().safeParse(p.contact).success) notFound();
  const { data, error } = await db.from("contacts").select(CONTACT_COLUMNS).eq("company_id", c.id).eq("id", p.contact).maybeSingle(); if (error) throw new Error("The contact could not be loaded."); if (!data) notFound();
  const k = contactRow.parse(data), sale = q.side === "purchases" ? false : q.side === "sales" || k.is_customer, side = sale ? "sales" : "purchases", d = range(c, q), rows = await report(db, "contact_statement", { p_company: c.id, p_contact: k.id, p_side: side, p_from: d.from, p_to: d.to }, statementRow), end = rows.at(-1)?.balance ?? 0, ages = await single(db, "contact_ages", { p_company: c.id, p_contact: k.id, p_side: side, p_date: d.to }, agesSchema);
  const says = end === 0 ? "Nothing is owed." : end < 0 ? `In credit by ${money(-end)}` : sale ? `Amount due to ${c.name}: ${money(end)}` : `Amount owed to ${k.name}: ${money(end)}`;
  return <><div className="print:hidden"><p className="mb-2"><Link className="text-brand underline" href={`/c/${c.id}/contacts/${k.id}`}>{k.name}</Link></p></div><H1>Statement of account</H1><ReportBar {...d} keep={{ side }} download={`/c/${c.id}/download/statement?${new URLSearchParams({ contact: k.id, side, from: d.from, to: d.to })}`} />
    <div className="mb-5 grid gap-5 sm:grid-cols-2"><div><p className="text-sm text-soft">From</p><p className="font-medium">{c.name}</p><p className="whitespace-pre-line">{c.address}</p>{c.vat_number && <p>VAT number {c.vat_number}</p>}</div><div><p className="text-sm text-soft">{sale ? "To" : "Supplier"}</p><p className="font-medium">{k.name}</p><p className="whitespace-pre-line">{k.address}</p></div></div><p className="mb-3">{ukDate(d.from)} to {ukDate(d.to)}</p>
    <Table head={["Date", "Details", "Reference", sale ? ">Charged" : ">Billed", ">Paid or credited", ">Balance"]}>{rows.map((r) => <tr key={r.row_no}><td>{ukDate(r.entry_date)}</td><td>{r.journal_id ? <Link className="text-brand underline print:text-ink print:no-underline" href={`/c/${c.id}/journals/${r.journal_id}`}>{r.description}</Link> : r.description}</td><td>{r.reference}</td><td className={num}>{r.charge ? formatPence(r.charge) : ""}</td><td className={num}>{r.payment ? formatPence(r.payment) : ""}</td><td className={num}>{formatPence(r.balance)}</td></tr>)}</Table><div className="mt-5 break-inside-avoid"><Table head={[">Not due", ">1 to 30 days late", ">31 to 60", ">61 to 90", ">Over 90", ">Unused credit", ">Total"]}><tr>{([ages.not_due, ages.days_30, ages.days_60, ages.days_90, ages.older, ages.credits && -ages.credits, ages.total]).map((n, i) => <td key={i} className={`${num} ${i === 6 ? "font-semibold" : ""}`}>{formatPence(n)}</td>)}</tr></Table><p className="mt-4 text-lg font-semibold" data-testid="statement-end">{says}</p>{sale && c.payment_details && <div className="mt-4"><p className="text-sm text-soft">How to pay</p><p className="whitespace-pre-line">{c.payment_details}</p></div>}</div></>;
}
