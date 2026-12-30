import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { RepeatsDue } from "@/components/repeats-due";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Bar, Empty, H2, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { DRAFT_COLUMNS, DRAFT_STATUS, dateSchema, draftRow, journalListRow, SOURCES } from "@/lib/schemas";

export const metadata: Metadata = { title: "Journals" };
const SIZE = 50;
export default async function Journals({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "journals"), q = await searchParams, base = `/c/${c.id}/journals`, edits = role === "owner" || role === "accountant";
  const search = one(q.q).slice(0, 100), day = (v: string) => (dateSchema.safeParse(v).success ? v : null), from = day(one(q.from)), to = day(one(q.to)), before = z.coerce.number().int().positive().safeParse(q.before);
  const [all, open] = await Promise.all([report(db, "list_journals", { p_company: c.id, p_search: search || null, p_from: from, p_to: to, p_before: before.success ? before.data : null, p_limit: SIZE + 1 }, journalListRow), db.from("journal_drafts").select(DRAFT_COLUMNS).eq("company_id", c.id).in("status", ["draft", "submitted", "rejected"]).order("journal_date")]);
  if (open.error) throw new Error("Drafts could not be loaded.");
  const rows = all.slice(0, SIZE), drafts = z.array(draftRow).parse(open.data), last = rows.at(-1), older = new URLSearchParams({ ...(search && { q: search }), ...(from && { from }), ...(to && { to }), before: String(last?.number ?? "") });
  return (
    <>
      <Bar title="Journals">{edits && <><Button asChild variant="outline"><Link href={`${base}/opening`}>Opening balances</Link></Button><Button asChild><Link href={`${base}/new`}>New journal</Link></Button></>}</Bar><RepeatsDue db={db} company={c.id} />
      {drafts.length > 0 && <><H2>Not posted yet</H2><Table head={["Date", "Description", "Status", ">Amount"]}>{drafts.map((d) => <tr key={d.id}><td>{ukDate(d.journal_date)}</td><td><Link className="text-brand underline" href={`${base}/drafts/${d.id}`}>{d.kind === "reversal" ? `Reversal: ${d.description}` : d.description}</Link></td><td><Tag tone={d.status === "submitted" ? "pick" : d.status === "rejected" ? "bad" : "info"}>{DRAFT_STATUS[d.status]}</Tag></td><td className={num}>{formatPence(d.total)}</td></tr>)}</Table><H2>Posted</H2></>}
      <form className="mb-4 grid items-end gap-3 sm:grid-cols-[2fr_1fr_1fr_auto]"><Input label="Search description, number or amount" name="q" defaultValue={search} /><Input label="From" name="from" type="date" defaultValue={from ?? ""} /><Input label="To" name="to" type="date" defaultValue={to ?? ""} /><Button variant="outline">Search</Button></form>
      {rows.length ? <Table head={[">No.", "Date", "Source", "Description", "Posted by", ">Amount"]}>{rows.map((j) => <tr key={j.id}><td className={num}><Link className="text-brand underline" href={`${base}/${j.id}`}>{j.number}</Link></td><td>{ukDate(j.journal_date)}</td><td>{SOURCES[j.source_type]}</td><td>{j.description}{j.reversed_by_number && <> <Tag tone="bad">Reversed by {j.reversed_by_number}</Tag></>}</td><td>{j.posted_by_name}</td><td className={num}>{formatPence(j.total)}</td></tr>)}</Table> : <Empty>{search || from || to ? "No journals match." : "No journals yet."}</Empty>}
      {all.length > SIZE && <Button asChild variant="outline" className="mt-4"><Link href={`?${older}`}>Older journals</Link></Button>}
    </>
  );
}
