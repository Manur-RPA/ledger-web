import type { Metadata } from "next";
import Link from "next/link";
import { AutoSelect } from "@/components/ledger-forms";
import { Pager, State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Bar, Empty, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { quoteListRow, STATES } from "@/lib/schemas";
import { skipOf } from "@/lib/trade";

export const metadata: Metadata = { title: "Quotes" };
const SIZE = 50, SHOW = ["draft", "sent", "expired", "accepted", "declined", "invoiced"];
export default async function Quotes({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "quotes"), q = await searchParams, search = one(q.q).slice(0, 100), state = SHOW.includes(one(q.state)) ? one(q.state) : "", skip = skipOf(q.skip), all = await report(db, "list_quotes", { p_company: c.id, p_state: state || null, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, quoteListRow), rows = all.slice(0, SIZE), base = `/c/${c.id}/quotes`;
  return <><Bar title="Quotes">{role !== "readonly" && <Button asChild><Link href={`${base}/new`}>New quote</Link></Button>}</Bar><form className="mb-4 grid items-end gap-3 sm:grid-cols-[2fr_1fr_auto]"><Input label="Search number, customer, reference or amount" name="q" defaultValue={search} /><AutoSelect key={state} label="Show" name="state" value={state} options={[["", "Everything"], ...SHOW.map((s): [string, string] => [s, STATES[s]![0]])]} /><Button variant="outline">Search</Button></form>
    {rows.length ? <Table head={["Number", "Date", "Valid until", "Customer", "Reference", "Status", ">Total"]}>{rows.map((r) => <tr key={r.id}><td><Link className="whitespace-nowrap text-brand underline" href={`${base}/${r.id}`}>{r.number}</Link></td><td>{ukDate(r.quote_date)}</td><td>{ukDate(r.expires_on)}</td><td>{r.contact_name}</td><td>{r.reference}</td><td><State state={r.state} /></td><td className={num}>{formatPence(r.total)}</td></tr>)}</Table> : <Empty>{search || state ? "Nothing matches." : "No quotes yet. A quote becomes an invoice in one step when the customer accepts."}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search, state }} /></>;
}
