import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { Empty, H1, H2, num, Table, Tag } from "@/components/ui/misc";
import { AdjustmentForm, UndoAdjustment } from "@/components/vat-forms";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { getAccounts, one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { ADJUSTMENTS, adjustmentRow, oldDebtRow, vatReturnRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "VAT adjustments" };
export default async function Adjustments({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "vat/adjustments"), want = one((await searchParams).document), books = role === "owner" || role === "accountant"; if (!c.vat_registered) return <><H1>VAT adjustments</H1><Empty>This company is not VAT registered.</Empty></>;
  const [got, open, accounts, debts] = await Promise.all([db.from("vat_adjustments").select(Object.keys(adjustmentRow.shape).join(",")).eq("company_id", c.id).order("created_at", { ascending: false }).limit(200), db.from("vat_returns").select("end_date,status").eq("company_id", c.id).order("end_date"), getAccounts(db, c.id), want ? report(db, "vat_old_debts", { p_company: c.id, p_date: today() }, oldDebtRow) : []]); if (got.error || open.error) throw new Error("The adjustments could not be loaded.");
  const rows = z.array(adjustmentRow).parse(got.data), periods = z.array(vatReturnRow.pick({ end_date: true, status: true })).parse(open.data), closed = periods.filter((p) => p.status === "approved").at(-1)?.end_date ?? "", next = periods.find((p) => p.status === "open")?.end_date, date = next && next < today() ? next : today(), d = debts.find((x) => x.document_id === want), amount = d ? formatPence(d.kind === "unpaid_bill" ? -d.due : d.due) : "";
  return <><H1>VAT adjustments</H1><p className="mb-3 text-soft">For VAT that no invoice, bill or bank line can record. Each one keeps its reason and who added it.</p>{rows.length ? <Table head={["Date", "Type", "Reason", "Box", ">Amount", ""]}>{rows.map((r) => <tr key={r.id}><td>{ukDate(r.tax_date)}</td><td>{ADJUSTMENTS[r.kind]}</td><td>{r.journal_id ? <Link className="text-brand underline" href={`/c/${c.id}/journals/${r.journal_id}`}>{r.reason}</Link> : r.reason}{r.error_period && <span className="block text-sm text-soft">Error in {r.error_period}, found {ukDate(r.discovered_on!)}</span>}</td><td>{r.box}</td><td className={num}>{formatPence(r.amount)}</td><td>{r.undone_at ? <Tag tone="bad">Undone</Tag> : r.tax_date <= closed ? <Tag tone="good">On a return</Tag> : books && <UndoAdjustment company={c.id} id={r.id} />}</td></tr>)}</Table> : <Empty>No adjustments.</Empty>}
    {books && <section id="add"><H2>Add an adjustment</H2><AdjustmentForm key={want} company={c.id} accounts={accounts} date={date} preset={d && { kind: d.kind, document: d.document_id, number: `${d.number}, ${d.contact}`, amount }} /></section>}</>;
}
