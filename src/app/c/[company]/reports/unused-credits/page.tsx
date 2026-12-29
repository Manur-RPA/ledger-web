import type { Metadata } from "next";
import Link from "next/link";
import { ReportBar } from "@/components/report-view";
import { Empty, H1, H2, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { range, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { DOCS, unusedRow, type DocType } from "@/lib/schemas";

export const metadata: Metadata = { title: "Unused credits" };
export default async function Unused({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, db } = await requireCompany((await params).company, "reports/unused-credits"), d = range(c, { to: (await searchParams).to }), all = await report(db, "unused_credits", { p_company: c.id, p_date: d.to }, unusedRow), base = `/c/${c.id}`;
  return <><H1>Unused credits</H1><p className="mb-3 text-soft">Payments and credit notes not yet used against an invoice or bill.</p><ReportBar {...d} single download={`${base}/download/unused-credits?to=${d.to}`} />{([["sales", "Customers"], ["purchases", "Suppliers"]] as const).map(([side, title]) => { const rows = all.filter((r) => r.side === side); return <section key={side}><H2>{title}</H2>{rows.length ? <Table head={["Number", "Type", "Name", "Date", ">Total", ">Not used"]}>{rows.map((r) => <tr key={r.id}><td><Link className="text-brand underline" href={r.kind === "payment" ? `${base}/payments/${r.id}` : `${base}/${DOCS[r.type as DocType].slug}/${r.id}`}>{r.number}</Link></td><td>{r.kind === "payment" ? "Payment" : DOCS[r.type as DocType].name}</td><td><Link className="text-brand underline" href={`${base}/contacts/${r.contact_id}`}>{r.contact}</Link></td><td>{ukDate(r.item_date)}</td><td className={num}>{formatPence(r.total)}</td><td className={num}>{formatPence(r.remaining)}</td></tr>)}<tr className="bg-head font-semibold"><td colSpan={5}>Total</td><td className={num}>{formatPence(rows.reduce((t, r) => t + r.remaining, 0))}</td></tr></Table> : <Empty>Nothing unused.</Empty>}</section>; })}</>;
}
