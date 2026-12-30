import type { Metadata } from "next";
import Link from "next/link";
import { RunRepeats } from "@/components/plan-forms";
import { State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Bar, Empty, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { everyText, REPEATS, repeatListRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Repeating entries" };
export default async function Repeating({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "repeating"), rows = await report(db, "list_repeats", { p_company: c.id }, repeatListRow), books = role === "owner" || role === "accountant", edits = role !== "readonly", due = rows.filter((r) => r.due && (books || r.kind !== "journal")).length, base = `/c/${c.id}/repeating`;
  return <><Bar title="Repeating entries">{edits && (["invoice", "bill", ...(books ? ["journal"] : [])] as const).map((k) => <Button key={k} asChild variant="outline"><Link href={`${base}/new?kind=${k}`}>Repeat {k === "invoice" ? "an" : "a"} {k}</Link></Button>)}</Bar>
    <p className="mb-4 max-w-2xl text-soft">Set these up once for rent, regular invoices or monthly journals. When one is due, press the button to make its draft. You check and approve each draft as usual.</p>
    {edits && <div className="mb-4">{due > 0 ? <RunRepeats company={c.id} label={`Make drafts for ${due} due ${due === 1 ? "entry" : "entries"}`} /> : rows.length > 0 && <p className="text-soft">Nothing is due today.</p>}</div>}
    {rows.length ? <Table head={["Name", "Type", "Customer or supplier", "How often", "Next date", "Status", ">Amount"]}>{rows.map((r) => <tr key={r.id}><td><Link className="text-brand underline" href={`${base}/${r.id}`}>{r.name}</Link></td><td>{REPEATS[r.kind]}</td><td>{r.contact_name}</td><td>{everyText(r)}</td><td className="whitespace-nowrap">{r.status === "ended" ? "" : ukDate(r.next_date)}</td><td>{r.due ? <Tag tone="pick">Due</Tag> : <State state={r.status} />}</td><td className={num}>{formatPence(r.total)}</td></tr>)}</Table> : <Empty>Nothing repeats yet. You can also open an invoice, bill or journal and press Repeat this.</Empty>}</>;
}
