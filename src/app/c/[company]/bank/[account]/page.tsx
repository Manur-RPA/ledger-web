import type { Metadata } from "next";
import Link from "next/link";
import { Accept, ExcludeShown } from "@/components/bank-forms";
import { AutoSelect } from "@/components/ledger-forms";
import { Pager } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert, Bar, Empty, num, Table, Tag } from "@/components/ui/misc";
import { requireBank } from "@/lib/bank";
import { ukDate } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { bankLineRow, LINE_STATUS } from "@/lib/schemas";
import { skipOf } from "@/lib/trade";

export const metadata: Metadata = { title: "Bank account" };
const SIZE = 50, SHOW: [string, string][] = [["review", "To review"], ["duplicates", "Possible duplicates"], ["matched", "Matched"], ["excluded", "Excluded"], ["all", "Everything"]];
export default async function BankPage({ params, searchParams }: { params: Promise<{ company: string; account: string }>; searchParams: Query }) {
  const { company: c, bank: b, db, base, edits, books } = await requireBank(await params, ""), q = await searchParams, show = SHOW.some(([k]) => k === q.show) ? one(q.show) : "review", search = one(q.q).slice(0, 100), skip = skipOf(q.skip), all = await report(db, "list_bank_lines", { p_company: c.id, p_account: b.id, p_status: show === "all" ? null : show, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, bankLineRow), rows = all.slice(0, SIZE), n = (k: string) => Number(one(q[k])) || 0, dup = show === "duplicates" ? rows.map((x) => x.id) : [];
  return <><Bar title={b.name}><Button asChild variant="outline"><Link href={`${base}/rules`}>Apply rules</Link></Button><Button asChild variant="outline"><Link href={`${base}/statements`}>Statements</Link></Button><Button asChild variant="outline"><Link href={`${base}/reconcile`}>{books ? "Reconcile" : "Reconciliations"}</Link></Button>{edits && b.is_active && <Button asChild><Link href={`${base}/import`}>Import statement</Link></Button>}</Bar>
    {n("added") > 0 && <Alert tone="good">{n("added")} lines added.{n("skipped") > 0 && ` ${n("skipped")} left out: no amount, or already covered by your opening balances or a finished reconciliation.`}</Alert>}{n("coded") > 0 && <Alert tone="good">{n("coded")} {n("coded") === 1 ? "line was" : "lines were"} coded by your bank rules.</Alert>}{q.rules === "failed" && <Alert tone="bad">The statement was saved, but your bank rules could not run. Press Apply rules to try again.</Alert>}{n("duplicates") > 0 && show === "review" && <Alert><Link className="underline" href="?show=duplicates">{n("duplicates")} may already have been imported.</Link> Check them before you match anything.</Alert>}{q.broken && <Alert tone="bad">The running balance in this file doesn&apos;t add up from line to line, so rows may be missing. Compare it with your bank.</Alert>}
    <form className="mb-4 grid items-end gap-3 sm:grid-cols-[2fr_1fr_auto]"><Input label="Search description or amount" name="q" defaultValue={search} /><AutoSelect key={show} label="Show" name="show" value={show} options={SHOW} /><Button variant="outline">Search</Button></form>
    {dup.length > 0 && edits && <div className="mb-4"><ExcludeShown key={dup.length} company={c.id} account={b.id} lines={dup} /></div>}
    {rows.length ? <Table head={["Date", "Description", ">Money in", ">Money out", show === "review" ? "Suggestion" : "Status", ""]}>{rows.map((l) => <tr key={l.id}><td className="whitespace-nowrap">{ukDate(l.line_date)}</td><td className="min-w-[180px] break-words"><Link className="hover:underline max-md:text-brand max-md:underline" href={`${base}/lines/${l.id}`}>{l.description}</Link> {l.possible_duplicate && l.status === "review" && <Tag tone="bad">Possible duplicate</Tag>}</td><td className={num}>{l.amount > 0 ? formatPence(l.amount) : ""}</td><td className={num}>{l.amount < 0 ? formatPence(-l.amount) : ""}</td>
      <td>{l.status !== "review" ? <><Tag tone={LINE_STATUS[l.status][1]}>{LINE_STATUS[l.status][0]}</Tag>{l.exclude_reason && <div className="text-soft">{l.exclude_reason}</div>}</> : l.suggest_kind && <div className="flex flex-wrap items-center gap-2"><span>{l.suggest_kind === "document" ? "Pays " : ""}{l.suggest_text}</span>{edits && <Accept company={c.id} account={b.id} line={l} />}</div>}</td><td><Link className="whitespace-nowrap text-brand underline" href={`${base}/lines/${l.id}`} aria-label={`Open ${l.description}`}>{l.status === "review" && edits ? "Sort out" : "Open"}</Link></td></tr>)}</Table> : <Empty>{search ? "Nothing matches." : show === "review" ? "Nothing to review." : "Nothing here."}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search, show }} /></>;
}
