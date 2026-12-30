import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AutoSelect } from "@/components/ledger-forms";
import { Pager, State } from "@/components/trade-view";
import { RepeatsDue } from "@/components/repeats-due";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Bar, Empty, num, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { DOCS, docTypeOf, documentListRow, STATES } from "@/lib/schemas";
import { skipOf } from "@/lib/trade";

type P = { params: Promise<{ company: string; list: string }>; searchParams: Query };
export async function generateMetadata({ params }: P): Promise<Metadata> { const t = docTypeOf((await params).list); return { title: t ? DOCS[t].plural : "Page not found" }; }
const SIZE = 50, FILTERS = { target: ["draft", "submitted", "rejected", "open", "unpaid", "part_paid", "overdue", "paid", "void"], credit: ["draft", "submitted", "rejected", "open", "used", "void"], expense: ["draft", "submitted", "rejected", "paid", "void"] };
export default async function Documents({ params, searchParams }: P) {
  const { company, list } = await params, type = docTypeOf(list); if (!type) notFound(); const { company: c, role, db } = await requireCompany(company, list), D = DOCS[type], q = await searchParams, search = one(q.q).slice(0, 100), states = FILTERS[type === "expense" ? "expense" : type === "invoice" || type === "bill" ? "target" : "credit"], state = states.includes(one(q.state)) ? one(q.state) : "", skip = skipOf(q.skip);
  const all = await report(db, "list_documents", { p_company: c.id, p_type: type, p_state: state || null, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, documentListRow), rows = all.slice(0, SIZE), dueCol = type === "invoice" || type === "bill", left = type !== "expense";
  return <><Bar title={D.plural}>{role !== "readonly" && <Button asChild><Link href={`/c/${c.id}/${list}/new`}>New {D.name.toLowerCase()}</Link></Button>}</Bar>{dueCol && <RepeatsDue db={db} company={c.id} />}
    <form className="mb-4 grid items-end gap-3 sm:grid-cols-[2fr_1fr_auto]"><Input label="Search number, name, reference or amount" name="q" defaultValue={search} /><AutoSelect key={state} label="Show" name="state" value={state} options={[["", "Everything"], ...states.map((s): [string, string] => [s, s === "open" ? "Anything open" : STATES[s]![0]])]} /><Button variant="outline">Search</Button></form>
    {rows.length ? <Table head={["Number", "Date", ...(dueCol ? ["Due"] : []), D.side === "sales" ? "Customer" : "Supplier", "Reference", "Status", ">Total", ...(left ? [">Left"] : [])]}>{rows.map((d) => <tr key={d.id}><td className="whitespace-nowrap"><Link className="whitespace-nowrap text-brand underline" href={`/c/${c.id}/${list}/${d.id}`}>{d.number ?? "Draft"}</Link></td><td>{ukDate(d.doc_date)}</td>{dueCol && <td>{ukDate(d.due_date)}</td>}<td>{d.contact_name}</td><td>{d.reference}</td><td><State state={d.state} /></td><td className={num}>{formatPence(d.total)}</td>{left && <td className={num}>{d.remaining ? formatPence(d.remaining) : ""}</td>}</tr>)}</Table> : <Empty>{search || state ? "Nothing matches." : `No ${D.plural.toLowerCase()} yet.`}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search, state }} /></>;
}
