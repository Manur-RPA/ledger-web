import type { Metadata } from "next";
import Link from "next/link";
import { Button } from "@/components/ui/button";
import { Bar, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { bankAccountRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Bank accounts" };
export default async function Banks({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "bank"), rows = await report(db, "list_bank_accounts", { p_company: c.id }, bankAccountRow), base = `/c/${c.id}`;
  return <><Bar title="Bank accounts">{role !== "readonly" && <Button asChild variant="outline"><Link href={`${base}/bank/transfer`}>Record transfer</Link></Button>}{(role === "owner" || role === "accountant") && <Button asChild variant="outline"><Link href={`${base}/accounts/new`}>Add account</Link></Button>}</Bar>
    <Table head={["Account", ">Books today", ">To review", ">Last statement", "Up to", "Reconciled to"]}>{rows.map((b) => <tr key={b.id}><td><Link className="text-brand underline" href={`${base}/bank/${b.id}`}>{b.name}</Link>{b.last4 && <span className="text-soft"> ending {b.last4}</span>} {!b.is_active && <Tag tone="bad">Off</Tag>}</td><td className={num}>{formatPence(b.ledger)}</td><td className={num}>{b.waiting ? <Link className="text-brand underline" href={`${base}/bank/${b.id}`}>{b.waiting}</Link> : 0}</td><td className={num}>{b.statement_balance === null ? "" : formatPence(b.statement_balance)}</td><td>{b.statement_date ? ukDate(b.statement_date) : ""}</td><td>{b.reconciled_to ? ukDate(b.reconciled_to) : <span className="text-soft">Never</span>}</td></tr>)}</Table></>;
}
