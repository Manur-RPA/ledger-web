import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { State } from "@/components/trade-view";
import { Alert, Empty, H1, H2, num, Table } from "@/components/ui/misc";
import { StartReturn } from "@/components/vat-forms";
import { requireCompany } from "@/lib/auth";
import { addDays, addMonths } from "@/lib/compare";
import { today, ukDate } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence, money } from "@/lib/money";
import { oldDebtRow, VAT_RETURN_COLUMNS, vatPartRow, vatReturnRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "VAT returns" };
export default async function VatReturns({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "vat/returns"), books = role === "owner" || role === "accountant", base = `/c/${c.id}`; if (!c.vat_registered) return <><H1>VAT returns</H1><Empty>This company is not VAT registered. An owner can change this in Settings.</Empty></>;
  const [got, parts, debts] = await Promise.all([db.from("vat_returns").select(VAT_RETURN_COLUMNS).eq("company_id", c.id).order("start_date", { ascending: false }), report(db, "vat_account", { p_company: c.id }, vatPartRow), report(db, "vat_old_debts", { p_company: c.id, p_date: today() }, oldDebtRow)]); if (got.error) throw new Error("The VAT returns could not be loaded.");
  const rows = z.array(vatReturnRow).parse(got.data), last = rows[0], start = last ? addDays(last.end_date, 1) : `${today().slice(0, 7)}-01`, end = addDays(addMonths(start, 3), -1), side = (n: number) => (n > 0 ? `${money(n)} owed to HMRC` : n < 0 ? `${money(-n)} owed to you` : "Nothing owed");
  return <><H1>VAT returns</H1><Alert>This app prepares the figures but does not send them to HMRC. File the return with software that HMRC recognises, then record it here. HMRC does not accept figures retyped or pasted from one VAT program to another, so ask your accountant how to link them.</Alert>
    {rows.length ? <Table head={["Period", "Status", ">Net VAT", "Filed"]}>{rows.map((r) => <tr key={r.id}><td><Link className="text-brand underline" href={`${base}/vat/returns/${r.id}`}>{ukDate(r.start_date)} to {ukDate(r.end_date)}</Link></td><td><State state={r.status} /></td><td className={num}>{r.box5 === null ? "" : `${formatPence(r.box5)} ${r.box3! >= r.box4! ? "to pay" : "to reclaim"}`}</td><td>{r.filed_on && ukDate(r.filed_on)}</td></tr>)}</Table> : <Empty>No VAT returns yet.</Empty>}
    {books && <><H2>Start a VAT return</H2><StartReturn company={c.id} start={start} end={end} first={!last} /></>}
    {debts.length > 0 && <><H2>Six months unpaid</H2><p className="mb-3 text-soft">VAT that may need adjusting, because an invoice was written off or a bill is unpaid. Only VAT on approved returns is listed. Ask your accountant if you are not sure.</p><Table head={["Document", "Name", "Due", ">Unpaid", "What to do", ""]}>{debts.map((d) => <tr key={d.document_id}><td><Link className="text-brand underline" href={`${base}/${d.kind === "unpaid_bill" ? "bills" : "invoices"}/${d.document_id}`}>{d.number}</Link></td><td>{d.contact}</td><td>{ukDate(d.relevant_date)}</td><td className={num}>{formatPence(d.unpaid)}</td><td>{d.kind === "unpaid_bill" ? (d.due > 0 ? `Repay ${money(d.due)} of VAT` : `Reclaim ${money(-d.due)} of VAT`) : d.due > 0 ? `You may be able to claim ${money(d.due)}` : `Give back ${money(-d.due)} of relief`}</td><td>{books && <Link className="text-brand underline" href={`${base}/vat/adjustments?${new URLSearchParams({ document: d.document_id })}#add`}>Adjust</Link>}</td></tr>)}</Table></>}
    <H2>VAT account</H2><Table head={["", ">Amount"]}>{parts.map((p, i) => <tr key={i} className={p.part === "ledger" ? "bg-head font-semibold" : undefined}><td>{p.id ? <Link className="text-brand underline" href={`${base}/vat/returns/${p.id}`}>{p.label}</Link> : p.label}</td><td className={num}>{side(p.amount)}</td></tr>)}</Table></>;
}
