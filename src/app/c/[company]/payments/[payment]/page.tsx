import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { AllocateForm, RefundForm, ReversePaymentForm } from "@/components/trade-forms";
import { Attachments } from "@/components/attachments";
import { RecordNav } from "@/components/record-nav";
import { Allocations } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar, H2 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { getMethods } from "@/lib/lists";
import { getAccounts } from "@/lib/ledger";
import { money } from "@/lib/money";
import { PAYMENT_COLUMNS, PAYMENT_KINDS, paymentRow } from "@/lib/schemas";
import { allocations, openItems } from "@/lib/trade";

export const metadata: Metadata = { title: "Payment" };
export default async function PaymentPage({ params }: { params: Promise<{ company: string; payment: string }> }) {
  const q = await params, { company: c, role, user, db } = await requireCompany(q.company, `payments/${q.payment}`); if (!z.uuid().safeParse(q.payment).success) notFound();
  const { data, error } = await db.from("payments").select(PAYMENT_COLUMNS).eq("company_id", c.id).eq("id", q.payment).maybeSingle(); if (error) throw new Error("The payment could not be loaded."); if (!data) notFound(); const p = paymentRow.parse(data), sale = p.side === "sales", edits = role !== "readonly", books = role === "owner" || role === "accountant";
  const [accounts, links, items, contact, methods] = await Promise.all([getAccounts(db, c.id), allocations(db, c.id, p.id), openItems(db, c.id, p.contact_id), db.from("contacts").select("name").eq("company_id", c.id).eq("id", p.contact_id).single(), getMethods(db, c.id)]), left = items.find((x) => x.id === p.id)?.remaining ?? 0, banks = accounts.filter((a) => a.is_bank && a.is_active), what = PAYMENT_KINDS[p.kind].toLowerCase(), base = `/c/${c.id}`;
  const facts: [string, React.ReactNode][] = [[sale ? "Customer" : "Supplier", <Link key="c" className="text-brand underline" href={`${base}/contacts/${p.contact_id}`}>{String(contact.data?.name ?? "")}</Link>], ["Date", ukDate(p.payment_date)], ["Amount", money(p.amount)], ["Not allocated", p.kind === "payment" && !p.reversed_on ? money(left) : null], ["Bank account", accounts.find((a) => a.id === p.bank_account_id)?.name], ["Payment method", methods.find((m) => m.id === p.method_id)?.name], [p.kind === "write_off" ? "Reason" : "Reference", p.reference]], last = links.reduce((d, x) => [d, x.allocated_on, x.removed_on ?? ""].sort().at(-1)!, p.payment_date);
  return <><RecordNav db={db} company={c.id} kind="payment" id={p.id} list={sale ? "money-in" : "money-out"} all={sale ? "All money in" : "All money out"} open="payments" /><Bar title={`${PAYMENT_KINDS[p.kind]} ${p.number}`} />{p.reversed_on && <Alert tone="bad">Reversed from {ukDate(p.reversed_on)}: {p.reversal_reason}. <Link className="underline" href={`${base}/journals/${p.reversal_journal_id}`}>See the reversing journal</Link></Alert>}{p.is_opening && <Alert>Brought forward from the old system.</Alert>}
    <dl className="mb-4 grid gap-3 sm:grid-cols-3">{facts.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt className="text-sm text-soft">{k}</dt><dd className="break-words">{v}</dd></div>)}</dl>{links.length > 0 && <><H2>{p.kind === "refund" ? "Refund of" : "Used for"}</H2><Allocations company={c.id} rows={links} remove={edits} /></>}
    <div className="mt-6 flex flex-wrap items-start gap-2.5">{left > 0 && edits && <AllocateForm key={`a${left}`} company={c.id} kind="payment" id={p.id} available={left} items={items.filter((x) => x.side === p.side && (x.type === "invoice" || x.type === "bill"))} />}{left > 0 && books && <RefundForm key={`r${left}`} company={c.id} kind="payment" id={p.id} side={p.side} available={left} banks={banks} from={p.payment_date} today={today()} />}{books && !p.reversed_on && <ReversePaymentForm company={c.id} id={p.id} date={last} what={what} />}<Button asChild variant="link" className="self-center"><Link href={`${base}/journals/${p.journal_id}`}>See the journal</Link></Button></div><Attachments db={db} company={c.id} kind="payment" record={p.id} role={role} user={user.id} /></>;
}
