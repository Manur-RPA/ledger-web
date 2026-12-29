import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { DateRange } from "@/components/ledger-view";
import { Empty, H1, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { range, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";

export const metadata: Metadata = { title: "General ledger" };
const row = z.object({ account_id: z.uuid(), code: z.string(), name: z.string(), opening: z.number(), debits: z.number(), credits: z.number(), year_end: z.number(), closing: z.number() });
export default async function GeneralLedger({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, db } = await requireCompany((await params).company, "reports/general-ledger"), { from, to } = range(c, await searchParams), rows = await report(db, "general_ledger", { p_company: c.id, p_from: from, p_to: to }, row), ye = rows.some((r) => r.year_end), f = (v: number) => (v ? formatPence(v) : ""), keys = ["opening", "debits", "credits", ...(ye ? ["year_end" as const] : []), "closing"] as const;
  return <><H1>General ledger</H1><DateRange from={from} to={to} /><p className="mb-4 text-soft">Positive balances are debits. Negative balances are credits. Open an account to see its entries.</p>{rows.length ? <Table head={["Code", "Account", ">Opening", ">Debits", ">Credits", ...(ye ? [">Year end"] : []), ">Closing"]}>{rows.map((r) => <tr key={r.account_id}><td>{r.code}</td><td><Link className="text-brand underline" href={`/c/${c.id}/accounts/${r.account_id}?${new URLSearchParams({ from, to })}`}>{r.name}</Link></td>{keys.map((k) => <td key={k} className={num}>{k === "closing" ? formatPence(r[k]) : f(r[k])}</td>)}</tr>)}<tr className="bg-head font-semibold"><td colSpan={2}>Total</td>{keys.map((k) => <td key={k} className={num}>{formatPence(rows.reduce((t, r) => t + r[k], 0))}</td>)}</tr></Table> : <Empty>Nothing is posted in these dates.</Empty>}</>;
}
