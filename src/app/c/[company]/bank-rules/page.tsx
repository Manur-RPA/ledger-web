import type { Metadata } from "next";
import Link from "next/link";
import { MoveRule } from "@/components/rule-forms";
import { Button } from "@/components/ui/button";
import { Bar, Empty, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { bankRuleRow, MATCH_HOW } from "@/lib/schemas";

export const metadata: Metadata = { title: "Bank rules" };
export default async function Rules({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "bank-rules"), rows = await report(db, "list_bank_rules", { p_company: c.id }, bankRuleRow), books = role === "owner" || role === "accountant", base = `/c/${c.id}/bank-rules`;
  return <><Bar title="Bank rules">{books && <Button asChild><Link href={`${base}/new`}>New rule</Link></Button>}</Bar><p className="mb-4 max-w-2xl text-soft">A rule chooses the account for a bank line from its description. Rules are tried from the top, and the first one that fits is used. A line that may pay an invoice or bill, or is already in the books, is always left for you.{!books && " Only an owner or accountant can change these."}</p>
    {rows.length ? <Table head={["Name", "When", "Account", "After import", ">Used", ...(books ? ["Order"] : [])]}>{rows.map((r, i) => <tr key={r.id}><td>{books ? <Link className="text-brand underline" href={`${base}/${r.id}`}>{r.name}</Link> : r.name} {!r.is_active && <Tag tone="bad">Off</Tag>}</td><td>Money {r.direction > 0 ? "in" : "out"}{r.bank_name && `, ${r.bank_name}`}, {MATCH_HOW[r.match_how]} “{r.match_text}”{r.min_amount !== null && `, from ${formatPence(r.min_amount)}`}{r.max_amount !== null && `, up to ${formatPence(r.max_amount)}`}</td><td>{r.account_name}</td><td>{r.on_import ? "Yes" : "No"}</td><td className={num}>{r.used}</td>{books && <td><MoveRule company={c.id} rule={r.id} name={r.name} first={i === 0} last={i === rows.length - 1} /></td>}</tr>)}</Table> : <Empty>No rules yet. You can also make one from a bank line, under Choose an account.</Empty>}</>;
}
