import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { DateRange } from "@/components/ledger-view";
import { Alert, Empty, H1, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { range, report, yearStart, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";

export const metadata: Metadata = { title: "Trial balance" };
const row = z.object({ account_id: z.uuid(), code: z.string(), name: z.string(), debit: z.number(), credit: z.number() });
export default async function TrialBalance({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, db } = await requireCompany((await params).company, "reports/trial-balance"), { from, to } = range(c, { to: (await searchParams).to }), rows = await report(db, "trial_balance", { p_company: c.id, p_to: to }, row), dr = rows.reduce((t, x) => t + x.debit, 0), cr = rows.reduce((t, x) => t + x.credit, 0);
  return <><H1>Trial balance</H1><DateRange from={from} to={to} single /><p className="mb-4 text-soft">Income and expenses count from {ukDate(yearStart(c, to))}. Earlier profit is in retained earnings.</p>{dr !== cr && <Alert tone="bad">The trial balance does not agree. Stop posting and report this.</Alert>}{rows.length ? <Table head={["Code", "Account", ">Debit", ">Credit"]}>{rows.map((r) => <tr key={r.account_id}><td>{r.code}</td><td><Link className="text-brand underline" href={`/c/${c.id}/accounts/${r.account_id}?${new URLSearchParams({ from, to })}`}>{r.name}</Link></td><td className={num}>{r.debit ? formatPence(r.debit) : ""}</td><td className={num}>{r.credit ? formatPence(r.credit) : ""}</td></tr>)}<tr className="bg-head font-semibold"><td colSpan={2}>Total</td><td className={num} data-testid="debits">{formatPence(dr)}</td><td className={num} data-testid="credits">{formatPence(cr)}</td></tr></Table> : <Empty>Nothing is posted up to this date.</Empty>}</>;
}
