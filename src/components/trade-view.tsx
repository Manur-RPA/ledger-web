import Link from "next/link";
import { RemoveAllocation } from "@/components/trade-forms";
import { DateRange } from "@/components/ledger-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert, Bar, Empty, H1, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { one, range, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { contactListRow, DOCS, PAYMENT_KINDS, paymentListRow, STATES, type Allocation, type DocType, type Side } from "@/lib/schemas";
import { controlRow, skipOf } from "@/lib/trade";
import { z } from "zod";

export const State = ({ state }: { state: string }) => { const [t, tone] = STATES[state] ?? [state, "info"]; return <Tag tone={tone}>{t}</Tag>; };
export function Pager({ skip, size, more, params }: { skip: number; size: number; more: boolean; params: Record<string, string> }) {
  const to = (n: number) => `?${new URLSearchParams({ ...Object.fromEntries(Object.entries(params).filter(([, v]) => v)), skip: String(n) })}`;
  return skip || more ? <div className="mt-4 flex gap-3">{skip > 0 && <Button asChild variant="outline"><Link href={to(Math.max(0, skip - size))}>Previous page</Link></Button>}{more && <Button asChild variant="outline"><Link href={to(skip + size)}>Next page</Link></Button>}</div> : null;
}
export function Allocations({ company, rows, remove }: { company: string; rows: Allocation[]; remove: boolean }) {
  if (!rows.length) return null;
  return <Table head={["What", "Number", "From", ">Amount", ""]}>{rows.map((a) => <tr key={a.id} className={a.removed_on ? "text-soft" : ""}><td>{a.other_kind === "document" ? DOCS[a.other_type as DocType].name : PAYMENT_KINDS[a.other_type as keyof typeof PAYMENT_KINDS]}</td><td><Link className="whitespace-nowrap text-brand underline" href={`/c/${company}/${a.other_kind === "document" ? DOCS[a.other_type as DocType].slug : "payments"}/${a.other_id}`}>{a.other_number}</Link></td><td>{ukDate(a.allocated_on)}</td><td className={num}>{formatPence(a.amount)}</td><td>{a.removed_on ? `Removed from ${ukDate(a.removed_on)}` : remove && a.can_remove && <RemoveAllocation company={company} id={a.id} number={a.other_number} />}</td></tr>)}</Table>;
}
const SIZE = 50;
export async function ContactList({ params, searchParams, side }: { params: Promise<{ company: string }>; searchParams: Query; side: Side }) {
  const page = side === "sales" ? "customers" : "suppliers", { company: c, role, db } = await requireCompany((await params).company, page), q = await searchParams, search = one(q.q).slice(0, 100), skip = skipOf(q.skip), all = await report(db, "list_contacts", { p_company: c.id, p_side: side, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, contactListRow), rows = all.slice(0, SIZE), who = side === "sales" ? "customer" : "supplier";
  return <><Bar title={side === "sales" ? "Customers" : "Suppliers"}>{(role === "owner" || role === "accountant") && <Button asChild variant="outline"><Link href={`/c/${c.id}/contacts/import?side=${side}`}>Import</Link></Button>}{role !== "readonly" && <Button asChild><Link href={`/c/${c.id}/contacts/new?side=${side}`}>New {who}</Link></Button>}</Bar><form className="mb-4 flex flex-wrap items-end gap-3"><Input label="Search name or email" name="q" defaultValue={search} /><Button variant="outline">Search</Button></form>
    {rows.length ? <Table head={["Name", "Email", "Phone", side === "sales" ? ">Owes you" : ">You owe", ">Overdue"]}>{rows.map((r) => <tr key={r.id}><td><Link className="text-brand underline" href={`/c/${c.id}/contacts/${r.id}`}>{r.name}</Link> {!r.is_active && <Tag tone="bad">Off</Tag>}</td><td>{r.email}</td><td className="whitespace-nowrap">{r.phone}</td><td className={num}>{formatPence(r.owed)}</td><td className={`${num} ${r.overdue ? "text-bad" : ""}`}>{formatPence(r.overdue)}</td></tr>)}</Table> : <Empty>{search ? "Nobody matches." : `No ${who}s yet.`}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search }} /></>;
}
export async function PaymentList({ params, searchParams, side }: { params: Promise<{ company: string }>; searchParams: Query; side: Side }) {
  const page = side === "sales" ? "money-in" : "money-out", { company: c, role, db } = await requireCompany((await params).company, page), q = await searchParams, search = one(q.q).slice(0, 100), skip = skipOf(q.skip), all = await report(db, "list_payments", { p_company: c.id, p_side: side, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, paymentListRow), rows = all.slice(0, SIZE);
  return <><Bar title={side === "sales" ? "Money in from customers" : "Money out to suppliers"}>{role !== "readonly" && <Button asChild><Link href={`/c/${c.id}/${page}/new`}>Record payment</Link></Button>}</Bar><p className="mb-4 text-soft">Refunds{side === "sales" ? " and write-offs" : ""} show here too.</p><form className="mb-4 flex flex-wrap items-end gap-3"><Input label="Search name, number, reference or amount" name="q" defaultValue={search} /><Button variant="outline">Search</Button></form>
    {rows.length ? <Table head={["Number", "Date", "Type", side === "sales" ? "Customer" : "Supplier", "Reference", ">Amount", ">Not allocated"]}>{rows.map((p) => <tr key={p.id}><td><Link className="whitespace-nowrap text-brand underline" href={`/c/${c.id}/payments/${p.id}`}>{p.number}</Link></td><td>{ukDate(p.payment_date)}</td><td>{PAYMENT_KINDS[p.kind]} {p.reversed_on && <Tag tone="bad">Reversed</Tag>}</td><td>{p.contact_name}</td><td>{p.reference}</td><td className={num}>{formatPence(p.amount)}</td><td className={num}>{p.remaining ? formatPence(p.remaining) : ""}</td></tr>)}</Table> : <Empty>{search ? "Nothing matches." : "Nothing yet."}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search }} /></>;
}
const agedRow = z.object({ contact_id: z.uuid(), name: z.string(), not_due: z.number(), days_30: z.number(), days_60: z.number(), days_90: z.number(), older: z.number(), credits: z.number(), total: z.number() }), KEYS = ["not_due", "days_30", "days_60", "days_90", "older", "credits", "total"] as const;
export async function Aged({ params, searchParams, side }: { params: Promise<{ company: string }>; searchParams: Query; side: Side }) {
  const sale = side === "sales", { company: c, db } = await requireCompany((await params).company, `reports/aged-${sale ? "debtors" : "creditors"}`), { from, to } = range(c, { to: (await searchParams).to ?? today() });
  const [rows, control] = await Promise.all([report(db, "aged_balances", { p_company: c.id, p_side: side, p_date: to }, agedRow), report(db, "control_check", { p_company: c.id, p_date: to }, controlRow)]), mine = control.filter((x) => (sale ? ["trade_debtors", "customer_advances"] : ["trade_creditors", "supplier_prepayments"]).includes(x.account)), wrong = mine.some((x) => x.difference);
  return <><H1>{sale ? "Aged debtors" : "Aged creditors"}</H1><DateRange from={from} to={to} single /><p className="mb-4 max-w-2xl text-soft">Columns show days past the due date. Unused credits and {sale ? "advances" : "prepayments"} come off the total.</p>
    {rows.length ? <Table head={[sale ? "Customer" : "Supplier", ">Not due", ">1 to 30", ">31 to 60", ">61 to 90", ">Over 90", ">Unused credit", ">Total"]}>{rows.map((r) => <tr key={r.contact_id}><td><Link className="text-brand underline" href={`/c/${c.id}/contacts/${r.contact_id}`}>{r.name}</Link></td>{KEYS.map((k) => <td key={k} className={num}>{k === "total" || r[k] ? formatPence(k === "credits" ? -r[k] : r[k]) : ""}</td>)}</tr>)}<tr className="bg-head font-semibold"><td>Total</td>{KEYS.map((k) => { const n = rows.reduce((t, r) => t + r[k], 0); return <td key={k} className={num} data-testid={`aged-${k}`}>{formatPence(k === "credits" && n ? -n : n)}</td>; })}</tr></Table> : <Empty>Nothing is owed on this date.</Empty>}
    {wrong ? <Alert tone="bad">This report does not agree with the ledger. Stop and report this.</Alert> : <p className="mt-3 text-soft">Agrees with the ledger: {mine.map((x) => `${x.name} ${formatPence(Math.abs(x.ledger))}`).join(", ")}.</p>}</>;
}
