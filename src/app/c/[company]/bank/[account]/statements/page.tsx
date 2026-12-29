import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { BroughtForwardForm, DeleteBroughtForward, Last4Form, RemoveImport } from "@/components/bank-forms";
import { Button } from "@/components/ui/button";
import { Bar, Empty, H2, num, Table, Tag } from "@/components/ui/misc";
import { requireBank } from "@/lib/bank";
import { ukDate, ukTime } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";

export const metadata: Metadata = { title: "Statements" };
const row = z.object({ id: z.uuid(), file_name: z.string(), line_count: z.number(), skipped: z.number(), first_date: z.string(), last_date: z.string(), opening_balance: z.number().nullable(), closing_balance: z.number().nullable(), balances_follow: z.boolean().nullable(), gap: z.boolean().nullable(), removed: z.boolean(), created_at: z.string(), created_by_name: z.string() }), item = z.object({ id: z.uuid(), item_date: z.string(), description: z.string(), amount: z.number() });
export default async function Statements({ params }: { params: Promise<{ company: string; account: string }> }) {
  const { company: c, bank: b, db, base, edits, books } = await requireBank(await params, "/statements"), [list, items, used, opening] = await Promise.all([report(db, "list_bank_imports", { p_company: c.id, p_account: b.id }, row), db.from("bank_opening_items").select("id,item_date,description,amount").eq("company_id", c.id).eq("account_id", b.id).order("item_date"), db.from("bank_match_entries").select("item_id").eq("company_id", c.id).eq("account_id", b.id).eq("active", "true"), db.from("opening_balances").select("opening_date").eq("company_id", c.id).order("opening_date")]);
  if (items.error || used.error || opening.error) throw new Error("The account could not be loaded."); const done = new Set(used.data.map((x) => x.item_id)), start = opening.data.at(-1)?.opening_date as string | undefined, bf = z.array(item).parse(items.data);
  return <><Bar title={`${b.name}: statements`}><Button asChild variant="outline"><Link href={base}>Back to lines</Link></Button></Bar>
    {list.length ? <Table head={["File", "Dates", ">Lines", ">Starts at", ">Ends at", "Imported", ""]}>{list.map((x) => <tr key={x.id} className={x.removed ? "text-soft" : ""}><td className="break-words">{x.file_name} {x.removed && <Tag tone="bad">Removed</Tag>} {x.gap && <Tag tone="bad">Doesn&apos;t follow the one before</Tag>} {x.balances_follow === false && <Tag tone="bad">Balances don&apos;t add up</Tag>}</td><td>{ukDate(x.first_date)} to {ukDate(x.last_date)}</td><td className={num}>{x.line_count}</td><td className={num}>{x.opening_balance === null ? "" : formatPence(x.opening_balance)}</td><td className={num}>{x.closing_balance === null ? "" : formatPence(x.closing_balance)}</td><td>{ukTime(x.created_at)}<div className="text-soft">{x.created_by_name}</div></td><td>{edits && !x.removed && <RemoveImport company={c.id} id={x.id} />}</td></tr>)}</Table> : <Empty>No statements yet.</Empty>}
    {books && <><H2>Account number</H2><p className="mb-3 text-soft">Only the last four digits are stored.</p><Last4Form company={c.id} account={b.id} last4={b.last4} /></>}
    {start && <><H2>Not cleared when you moved here</H2><p className="mb-3 max-w-2xl text-soft">Payments that were in your old books by {ukDate(start)} but reached the bank later, such as an uncashed cheque. Without them, your first statement won&apos;t reconcile.</p>{bf.length > 0 && <Table head={["Date", "Description", ">Money in", ">Money out", ""]}>{bf.map((x) => <tr key={x.id}><td>{ukDate(x.item_date)}</td><td>{x.description}</td><td className={num}>{x.amount > 0 ? formatPence(x.amount) : ""}</td><td className={num}>{x.amount < 0 ? formatPence(-x.amount) : ""}</td><td>{done.has(x.id) ? <Tag tone="good">Cleared</Tag> : books && !b.reconciled_to && <DeleteBroughtForward company={c.id} item={x.id} what={x.description} />}</td></tr>)}</Table>}{books && !b.reconciled_to && <div className="mt-4"><BroughtForwardForm company={c.id} account={b.id} max={start} /></div>}</>}</>;
}
