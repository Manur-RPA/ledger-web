import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { Button } from "@/components/ui/button";
import { Bar, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getAccounts, report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { SUBTYPES, type Account } from "@/lib/schemas";

export const metadata: Metadata = { title: "Chart of accounts" };
export default async function Accounts({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "accounts"), edits = role === "owner" || role === "accountant", base = `/c/${c.id}/accounts`;
  const [accounts, tb] = await Promise.all([getAccounts(db, c.id), report(db, "trial_balance", { p_company: c.id, p_to: today() }, z.object({ account_id: z.uuid(), debit: z.number(), credit: z.number() }))]), bal = new Map(tb.map((x) => [x.account_id, x]));
  const under = new Map<string | null, Account[]>(); accounts.forEach((a) => under.set(a.parent_id, [...(under.get(a.parent_id) ?? []), a])); const tree = (p: string | null, depth: number): [Account, number][] => (under.get(p) ?? []).flatMap((a) => [[a, depth] as [Account, number], ...tree(a.id, depth + 1)]);
  return <><Bar title="Chart of accounts">{edits && <Button asChild variant="outline"><Link href={`${base}/import`}>Import</Link></Button>}{edits && <Button asChild><Link href={`${base}/new`}>Add account</Link></Button>}</Bar><p className="mb-4 text-soft">Balances are at today&apos;s date.</p><Table head={["Code", "Name", "Type", ">Debit", ">Credit", ""]}>{tree(null, 0).map(([a, depth]) => { const b = bal.get(a.id); return <tr key={a.id}><td>{a.code}</td><td style={{ paddingLeft: 12 + depth * 20 }}><Link className="text-brand underline" href={`${base}/${a.id}`}>{a.name}</Link> {a.is_bank && <Tag tone="pick">Bank</Tag>} {a.system_key && <Tag>System</Tag>} {!a.is_active && <Tag tone="bad">Off</Tag>}</td><td>{SUBTYPES[a.subtype]}</td><td className={num}>{b?.debit ? formatPence(b.debit) : ""}</td><td className={num}>{b?.credit ? formatPence(b.credit) : ""}</td><td>{edits && <Link className="text-brand underline" href={`${base}/${a.id}/edit`} aria-label={`Edit ${a.name}`}>Edit</Link>}</td></tr>; })}</Table></>;
}
