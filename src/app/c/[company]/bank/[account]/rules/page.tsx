import type { Metadata } from "next";
import Link from "next/link";
import { ApplyRules } from "@/components/rule-forms";
import { Button } from "@/components/ui/button";
import { Bar, Empty, H2, num, Table } from "@/components/ui/misc";
import { requireBank } from "@/lib/bank";
import { ukDate } from "@/lib/format";
import { report } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { rulePreviewRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Apply rules" };
export default async function ApplyPage({ params }: { params: Promise<{ company: string; account: string }> }) {
  const { company: c, bank: b, db, base, edits } = await requireBank(await params, "/rules"), rows = await report(db, "preview_bank_rules", { p_company: c.id, p_account: b.id }, rulePreviewRow), ready = rows.filter((r) => !r.hold), held = rows.filter((r) => r.hold);
  const list = (all: typeof rows, why: boolean) => <Table head={["Date", "Description", ">Money in", ">Money out", "Rule", why ? "Why it is left" : "Account"]}>{all.map((r) => <tr key={r.line_id}><td className="whitespace-nowrap">{ukDate(r.line_date)}</td><td className="break-words"><Link className="text-brand underline" href={`${base}/lines/${r.line_id}`}>{r.description}</Link></td><td className={num}>{r.amount > 0 ? formatPence(r.amount) : ""}</td><td className={num}>{r.amount < 0 ? formatPence(-r.amount) : ""}</td><td>{r.rule_name}</td><td>{why ? r.hold : r.account_name}</td></tr>)}</Table>;
  return <><Bar title="Apply rules"><Button asChild variant="outline"><Link href={`/c/${c.id}/bank-rules`}>Bank rules</Link></Button><Button asChild variant="outline"><Link href={base}>Back to {b.name}</Link></Button></Bar>
    {rows.length ? <p className="mb-4 text-soft">Check this list first. Each line can be undone afterwards.{rows.length === 500 && " Only the first 500 are shown."}</p> : <Empty>No waiting line fits a rule.</Empty>}{edits && b.is_active && <ApplyRules company={c.id} account={b.id} ready={ready.length} />}
    {ready.length > 0 && <><H2>Ready</H2>{list(ready, false)}</>}{held.length > 0 && <><H2>Left for you</H2>{list(held, true)}</>}</>;
}
