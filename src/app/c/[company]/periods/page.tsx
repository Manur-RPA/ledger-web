import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { PeriodControls } from "@/components/ledger-forms";
import { Button } from "@/components/ui/button";
import { Bar, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { report, yearStart, type Query } from "@/lib/ledger";
import { dateSchema, PERIOD, periodSchema } from "@/lib/schemas";

export const metadata: Metadata = { title: "Periods" };
const row = z.object({ start_date: z.string(), end_date: z.string(), status: periodSchema, journals: z.number(), waiting: z.number(), ended: z.boolean() });
export default async function Periods({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "periods"), y = dateSchema.safeParse((await searchParams).year), at = y.success ? y.data : today(), edits = role === "owner" || role === "accountant";
  const rows = await report(db, "list_periods", { p_company: c.id, p_year_containing: at }, row), first = rows[0]!, last = rows.at(-1)!, step = (n: number) => `${Number(first.start_date.slice(0, 4)) + n}${first.start_date.slice(4)}`;
  return <><Bar title={`Year ${ukDate(first.start_date)} to ${ukDate(last.end_date)}`}><Button asChild variant="outline"><Link href={`?year=${step(-1)}`}>Previous year</Link></Button>{first.start_date < yearStart(c, today()) && <Button asChild variant="outline"><Link href={`?year=${step(1)}`}>Next year</Link></Button>}</Bar><p className="mb-4 max-w-2xl text-soft">In review, only owners and accountants can post. Once locked, nobody can. Locking a period also locks everything before it.</p><Table head={edits ? ["Period", "Status", ">Journals", ">Waiting for approval", "Change"] : ["Period", "Status", ">Journals", ">Waiting for approval"]}>{rows.map((r) => <tr key={r.start_date}><td className="whitespace-nowrap">{ukDate(r.start_date)} to {ukDate(r.end_date)}</td><td><Tag tone={r.status === "locked" ? "good" : r.status === "review" ? "pick" : "info"}>{PERIOD[r.status]}</Tag></td><td className={num}>{r.journals}</td><td className={num}>{r.waiting}</td>{edits && <td><PeriodControls key={r.status} company={c.id} start={r.start_date} name={`${ukDate(r.start_date)} to ${ukDate(r.end_date)}`} status={r.status} ended={r.ended} /></td>}</tr>)}</Table></>;
}
