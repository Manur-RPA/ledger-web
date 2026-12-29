import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { FinishForm, UndoReconciliation } from "@/components/bank-forms";
import { OutstandingList } from "@/components/bank-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert, Bar, Empty, H2, num, Table, Tag } from "@/components/ui/misc";
import { positionRow, reconciliationRow, RECONCILIATION_COLUMNS, requireBank } from "@/lib/bank";
import { ukDate, ukTime } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence, money, parseSigned } from "@/lib/money";
import { dateSchema, outstandingRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Reconcile" };
export default async function Reconcile({ params, searchParams }: { params: Promise<{ company: string; account: string }>; searchParams: Query }) {
  const { company: c, bank: b, db, base, books } = await requireBank(await params, "/reconcile"), q = await searchParams, date = dateSchema.safeParse(q.date), balance = parseSigned(one(q.balance)), asked = books && date.success && !!one(q.balance).trim(), past = await db.from("bank_reconciliations").select(RECONCILIATION_COLUMNS).eq("company_id", c.id).eq("account_id", b.id).order("number"); if (past.error) throw new Error("The reconciliations could not be loaded."); const list = z.array(reconciliationRow).parse(past.data).reverse(), latest = list.find((r) => !r.undone_at);
  const [pos, items] = asked && balance !== null ? await Promise.all([report(db, "bank_position", { p_company: c.id, p_account: b.id, p_date: date.data }, positionRow), report(db, "bank_outstanding", { p_company: c.id, p_account: b.id, p_date: date.data }, outstandingRow)]) : [[], []], x = pos[0], gap = x && balance !== null ? balance - x.cleared - x.waiting : 0, ready = x && !x.waiting_count && balance === x.cleared;
  return <><Bar title={`Reconcile ${b.name}`}><Button asChild variant="outline"><Link href={base}>Back to lines</Link></Button></Bar>
    {books && <><p className="mb-4 max-w-2xl text-soft">Enter the closing date and balance from your bank statement. {latest ? `Last reconciled to ${ukDate(latest.statement_date)} at ${money(latest.statement_balance)}.` : "This account has never been reconciled."}</p><form className="mb-5 flex flex-wrap items-end gap-3"><Input label="Statement date" name="date" type="date" defaultValue={date.success ? date.data : b.statement_date ?? ""} required /><Input label="Closing balance (£)" name="balance" defaultValue={one(q.balance) || (b.statement_balance === null ? "" : formatPence(b.statement_balance))} hint="Use a minus if overdrawn." required /><Button variant="outline">Compare</Button></form></>}
    {asked && balance === null && <Alert tone="bad">Enter the balance like 1,250.00 or -50.00.</Alert>}
    {x && balance !== null && date.success && <><dl className="max-w-lg">{([["Balance in your books", x.ledger], ["Less items not on the statement yet", -x.outstanding], ["Bank lines still to review", x.waiting], ["What the statement should say", x.cleared + x.waiting], ["What the statement says", balance], ["Difference", gap]] as const).map(([k, v], i) => <div key={k} className={`flex justify-between gap-4 px-3 py-1.5 ${i === 3 || i === 5 ? "border-t-2 border-ink font-semibold" : ""} ${i === 5 ? (v ? "text-bad" : "text-good") : ""}`}><dt>{k}</dt><dd data-testid={i === 5 ? "difference" : undefined}>{formatPence(v)}</dd></div>)}</dl>
      <div className="my-4">{ready ? <FinishForm key={`${date.data}${balance}`} company={c.id} account={b.id} date={date.data} balance={formatPence(balance)} /> : x.waiting_count ? <Alert><Link className="underline" href={base}>{x.waiting_count} bank {x.waiting_count === 1 ? "line needs" : "lines need"} reviewing</Link> before you can finish.</Alert> : <Alert tone="bad">The statement differs by {money(Math.abs(gap))}. Look for a missing statement, a line excluded by mistake, or a payment that wasn&apos;t cleared when you moved here. Don&apos;t post a journal just to make it agree.</Alert>}</div><H2>In your books but not on the statement yet</H2><OutstandingList company={c.id} items={items} /></>}
    <H2>History</H2>{list.length ? <Table head={[">No.", "Up to", ">Statement", ">Books", ">Outstanding", "Finished", ""]}>{list.map((r) => <tr key={r.id} className={r.undone_at ? "text-soft" : ""}><td className={num}><Link className="text-brand underline" href={`${base}/reconcile/${r.id}`}>{r.number}</Link></td><td>{ukDate(r.statement_date)}</td><td className={num}>{formatPence(r.statement_balance)}</td><td className={num}>{formatPence(r.ledger_balance)}</td><td className={num}>{formatPence(r.outstanding)}</td><td>{ukTime(r.completed_at)}</td><td>{r.undone_at ? <><Tag tone="bad">Undone</Tag> {r.undo_reason}</> : books && r.id === latest?.id && <UndoReconciliation company={c.id} id={r.id} />}</td></tr>)}</Table> : <Empty>None yet.</Empty>}</>;
}
