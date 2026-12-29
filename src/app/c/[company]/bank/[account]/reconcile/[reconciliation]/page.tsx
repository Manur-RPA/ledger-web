import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { OutstandingList } from "@/components/bank-view";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { Alert, H1, H2 } from "@/components/ui/misc";
import { reconciliationRow, RECONCILIATION_COLUMNS, requireBank } from "@/lib/bank";
import { ukDate, ukTime } from "@/lib/format";
import { formatPence } from "@/lib/money";
import { outstandingRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Reconciliation" };
/** The figures stored on the day it was finished, not worked out again. */
export default async function Reconciliation({ params }: { params: Promise<{ company: string; account: string; reconciliation: string }> }) {
  const p = await params, { company: c, bank: b, db, base } = await requireBank(p, `/reconcile/${p.reconciliation}`); if (!z.uuid().safeParse(p.reconciliation).success) notFound(); const { data, error } = await db.from("bank_reconciliations").select(`${RECONCILIATION_COLUMNS},items`).eq("company_id", c.id).eq("account_id", b.id).eq("id", p.reconciliation).maybeSingle(); if (error) throw new Error("The reconciliation could not be loaded."); if (!data) notFound(); const r = reconciliationRow.extend({ items: z.array(outstandingRow) }).parse(data), who = await db.from("profiles").select("full_name,email").eq("id", r.completed_by).maybeSingle();
  return <><div className="mb-5 flex gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><Link href={`${base}/reconcile`}>Back</Link></Button></div><H1>Bank reconciliation {r.number}</H1><p className="mb-4">{c.name}. {b.name}{b.last4 && ` ending ${b.last4}`}. Statement to {ukDate(r.statement_date)}. Finished {ukTime(r.completed_at)} by {String(who.data?.full_name ?? who.data?.email ?? "a former user")}.</p>{r.undone_at && <Alert tone="bad">Undone {ukTime(r.undone_at)}: {r.undo_reason}</Alert>}<dl className="max-w-lg">{([["Balance in the books", r.ledger_balance], ["Less outstanding items", -r.outstanding], ["Balance on the statement", r.statement_balance]] as const).map(([k, v], i) => <div key={k} className={`flex justify-between px-3 py-1.5 ${i === 2 ? "border-t-2 border-ink font-semibold" : ""}`}><dt>{k}</dt><dd>{formatPence(v)}</dd></div>)}</dl><H2>Outstanding items</H2><OutstandingList company={c.id} items={r.items} /></>;
}
