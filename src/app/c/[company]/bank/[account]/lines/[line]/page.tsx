import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { CodeForm, ExcludeForm, MatchForm, PayForm, RestoreButton, TransferLineForm, UndoMatchForm } from "@/components/bank-forms";
import { AutoSelect } from "@/components/ledger-forms";
import { Button } from "@/components/ui/button";
import { Alert, Bar, H2, num, Table, Tag } from "@/components/ui/misc";
import { requireBank } from "@/lib/bank";
import { cn } from "@/lib/cn";
import { ukDate } from "@/lib/format";
import { getAccounts, one, report, type Query } from "@/lib/ledger";
import { formatPence, money } from "@/lib/money";
import { bankEntryRow, bankLineRow, LINE_STATUS } from "@/lib/schemas";
import { chooseContacts, openItems, vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "Bank line" };
const lineRow = z.object({ id: z.uuid(), line_date: z.string(), description: z.string(), amount: z.number(), status: z.enum(["review", "matched", "excluded"]), possible_duplicate: z.boolean(), exclude_reason: z.string().nullable() }), part = z.object({ part: z.enum(["line", "journal", "item"]), id: z.uuid(), entry_date: z.string(), description: z.string(), number: z.number().nullable(), amount: z.number() });
export default async function LinePage({ params, searchParams }: { params: Promise<{ company: string; account: string; line: string }>; searchParams: Query }) {
  const p = await params, { company: c, bank: b, db, base, edits, books } = await requireBank(p, `/lines/${p.line}`), q = await searchParams; if (!z.uuid().safeParse(p.line).success) notFound(); const got = await db.from("bank_lines").select("id,line_date,description,amount,status,possible_duplicate,exclude_reason").eq("company_id", c.id).eq("account_id", b.id).eq("id", p.line).maybeSingle(); if (got.error) throw new Error("The bank line could not be loaded."); const parsed = lineRow.safeParse(got.data); if (!parsed.success) notFound(); const l = parsed.data, at = { company: c.id, account: b.id, line: l.id }, sale = l.amount > 0;
  const TABS: [string, string][] = [["match", "Match an entry"], ["pay", sale ? "Customer payment" : "Supplier payment"], ["code", "Choose an account"], ["transfer", "Transfer"], ["exclude", "Exclude"]], tab = TABS.some(([k]) => k === q.how) ? one(q.how) : one(q.contact) ? "pay" : "match";
  const top = <><Bar title={`${sale ? "Money in" : "Money out"}: ${money(Math.abs(l.amount))}`}><Button asChild variant="outline"><Link href={base}>Back to {b.name}</Link></Button></Bar><p className="mb-4 break-words">{ukDate(l.line_date)} · {l.description} <Tag tone={LINE_STATUS[l.status][1]}>{LINE_STATUS[l.status][0]}</Tag></p></>;
  if (l.status === "excluded") return <>{top}<Alert>Excluded: {l.exclude_reason}</Alert>{edits && <RestoreButton company={c.id} line={l.id} />}</>;
  if (l.status === "matched") {
    const [parts, link] = await Promise.all([report(db, "list_bank_match", { p_company: c.id, p_line: l.id }, part), db.from("bank_match_lines").select("match_id").eq("company_id", c.id).eq("line_id", l.id).eq("active", "true").maybeSingle()]), id = String(link.data?.match_id ?? ""), m = id ? await db.from("bank_matches").select("kind").eq("company_id", c.id).eq("id", id).maybeSingle() : null, closed = b.reconciled_to !== null && l.line_date <= b.reconciled_to;
    return <>{top}<Table head={["", "Date", "Description", ">Money in", ">Money out"]}>{parts.map((x) => <tr key={x.id}><td>{x.part === "line" ? "Bank" : "Books"}</td><td>{ukDate(x.entry_date)}</td><td>{x.part === "journal" ? <Link className="text-brand underline" href={`/c/${c.id}/journals/${x.id}`}>{x.description}</Link> : x.description}</td><td className={num}>{x.amount > 0 ? formatPence(x.amount) : ""}</td><td className={num}>{x.amount < 0 ? formatPence(-x.amount) : ""}</td></tr>)}</Table><div className="mt-5">{closed ? <p className="text-soft">This is part of the reconciliation up to {ukDate(b.reconciled_to!)}, so it can&apos;t be changed.</p> : edits && id && <UndoMatchForm company={c.id} match={id} posted={m?.data?.kind !== "matched"} />}</div></>;
  }
  if (!edits) return top;
  const nav = <nav aria-label="Ways to deal with this line" className="mb-5 flex gap-1 overflow-x-auto border-b border-line">{TABS.map(([k, t]) => <Link key={k} href={`?how=${k}`} aria-current={tab === k ? "page" : undefined} className={cn("whitespace-nowrap border-b-2 px-3 py-2", tab === k ? "border-brand font-semibold text-brand" : "border-transparent hover:border-line")}>{t}</Link>)}</nav>; let body;
  if (tab === "match") { const [entries, others] = await Promise.all([report(db, "list_bank_entries", { p_company: c.id, p_line: l.id, p_limit: 200 }, bankEntryRow), report(db, "list_bank_lines", { p_company: c.id, p_account: b.id, p_status: "review", p_limit: 100 }, bankLineRow)]); body = <MatchForm {...at} amount={l.amount} entries={entries} others={others.filter((x) => x.id !== l.id && x.amount > 0 === sale)} />; }
  else if (tab === "pay") { const contacts = await chooseContacts(db, c.id, sale ? "sales" : "purchases"), who = contacts.find((x) => x.id === one(q.contact)), items = who ? await openItems(db, c.id, who.id) : []; body = <><form className="mb-5 max-w-sm"><input type="hidden" name="how" value="pay" /><AutoSelect label={sale ? "Customer" : "Supplier"} name="contact" value={who?.id ?? ""} options={[["", "Choose"], ...contacts.map((x): [string, string] => [x.id, x.name])]} /></form>{who ? <PayForm key={who.id} {...at} amount={l.amount} contact={who.id} items={items.filter((x) => x.type === (sale ? "invoice" : "bill"))} /> : <p className="max-w-2xl text-soft">{sale ? "For a refund from a supplier, open the credit note or payment and record the refund there. Then come back and match it." : "For a refund to a customer, open the credit note or payment and record the refund there. Then come back and match it."}</p>}</>; }
  else if (tab === "code") { const [accounts, vat, last] = await Promise.all([getAccounts(db, c.id), vatCodes(db, c.id), report(db, "last_bank_coding", { p_company: c.id, p_line: l.id }, z.object({ account_id: z.uuid(), vat_code: z.string() }))]); body = <><CodeForm {...at} amount={l.amount} accounts={accounts} vat={vat} last={last[0]} />{books && <p className="mt-5"><Link className="text-brand underline" href={`/c/${c.id}/bank-rules/new?line=${l.id}`}>Make a rule from this line</Link></p>}</>; }
  else if (tab === "transfer") body = <TransferLineForm {...at} amount={l.amount} banks={(await getAccounts(db, c.id)).filter((a) => a.is_bank && a.is_active && a.id !== b.id)} />; else body = <ExcludeForm company={c.id} account={b.id} lines={[l.id]} />;
  return <>{top}{l.possible_duplicate && <Alert>A line with the same date, amount and description was already here. Check it isn&apos;t the same one.</Alert>}<H2>What is this?</H2>{nav}{body}</>;
}
