import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { DateRange } from "@/components/ledger-view";
import { Button } from "@/components/ui/button";
import { Bar, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { getAccounts, range, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { SUBTYPES } from "@/lib/schemas";

export const metadata: Metadata = { title: "Account" };
const row = z.object({ row_no: z.number(), total_rows: z.number(), entry_date: z.string(), journal_id: z.uuid().nullable(), journal_number: z.number().nullable(), description: z.string(), note: z.string().nullable(), debit: z.number(), credit: z.number(), balance: z.number() });
const summary = z.object({ account_id: z.uuid(), opening: z.number(), closing: z.number() }), SIZE = 100;
export default async function AccountPage({ params, searchParams }: { params: Promise<{ company: string; account: string }>; searchParams: Query }) {
  const p = await params, { company: c, role, db } = await requireCompany(p.company, `accounts/${p.account}`), a = (await getAccounts(db, c.id)).find((x) => x.id === p.account); if (!a) notFound();
  const q = await searchParams, { from, to } = range(c, q), n = z.coerce.number().int().min(0).max(1e7).safeParse(q.skip ?? 0), skip = n.success ? n.data : 0;
  const [rows, gl] = await Promise.all([report(db, "account_ledger", { p_company: c.id, p_account: a.id, p_from: from, p_to: to, p_offset: skip, p_limit: SIZE }, row), report(db, "general_ledger", { p_company: c.id, p_from: from, p_to: to }, summary)]), s = gl.find((x) => x.account_id === a.id), total = rows[0]?.total_rows ?? 0, page = (k: number) => `?${new URLSearchParams({ from, to, skip: String(k) })}`;
  return (
    <>
      <Bar title={`${a.code} ${a.name}`}>{(role === "owner" || role === "accountant") && <Button asChild variant="outline"><Link href={`/c/${c.id}/accounts/${a.id}/edit`}>Edit account</Link></Button>}</Bar><p className="mb-4 text-soft">{SUBTYPES[a.subtype]}. Positive balances are debits. Negative balances are credits.</p><DateRange from={from} to={to} />
      <Table head={["Date", ">Journal", "Description", ">Debit", ">Credit", ">Balance"]}>{skip === 0 && <tr><td colSpan={5}>Brought forward</td><td className={num}>{formatPence(s?.opening ?? 0)}</td></tr>}{rows.map((r) => <tr key={r.row_no}><td>{ukDate(r.entry_date)}</td><td className={num}>{r.journal_id && <Link className="text-brand underline" href={`/c/${c.id}/journals/${r.journal_id}`}>{r.journal_number}</Link>}</td><td>{r.description}{r.note && <div className="text-soft">{r.note}</div>}</td><td className={num}>{r.debit ? formatPence(r.debit) : ""}</td><td className={num}>{r.credit ? formatPence(r.credit) : ""}</td><td className={num}>{formatPence(r.balance)}</td></tr>)}{skip + rows.length >= total && <tr className="bg-head font-semibold"><td colSpan={5}>Balance at {ukDate(to)}</td><td className={num}>{formatPence(s?.closing ?? 0)}</td></tr>}</Table>
      <div className="mt-4 flex gap-3">{skip > 0 && <Button asChild variant="outline"><Link href={page(Math.max(0, skip - SIZE))}>Earlier entries</Link></Button>}{skip + rows.length < total && <Button asChild variant="outline"><Link href={page(skip + SIZE)}>Later entries</Link></Button>}</div>
    </>
  );
}
