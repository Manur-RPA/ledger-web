import type { Metadata } from "next";
import { lines, ReportBar, Statement } from "@/components/report-view";
import { Alert, H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import type { Query } from "@/lib/ledger";
import { chosen, loadBalance } from "@/lib/reports";

export const metadata: Metadata = { title: "Balance sheet" };
export default async function BalanceSheet({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, db } = await requireCompany((await params).company, "reports/balance-sheet"), q = await searchParams, d = chosen(c, { to: q.to, against: q.against === "year" ? "year" : "none" }), r = await loadBalance(db, c, d), { now, before } = r.headline, sum = (label: string, s: { total: number; compare: number }, minus = false) => ({ label, now: s.total, before: s.compare, strong: true, minus });
  return <><H1>Balance sheet</H1><p className="mb-3 text-soft">{c.name}, at the end of {ukDate(d.to)}. Amounts in pounds. Debts are in brackets.</p><ReportBar {...d} single download={`/c/${c.id}/download/balance-sheet?${new URLSearchParams({ to: d.to, against: d.against })}`} />{!(now.balanced && before.balanced) && <Alert tone="bad">The balance sheet does not balance. Stop posting and report this.</Alert>}
    <Statement heads={[ukDate(d.to), ...(d.before ? [ukDate(d.before.to)] : [])]} link={(id) => `/c/${c.id}/accounts/${id}?${new URLSearchParams({ to: d.to })}`} blocks={[
      { title: "Fixed assets", lines: lines(r.fixed_asset) }, { lines: [sum("Total fixed assets", r.fixed_asset)] }, { title: "Current assets", lines: lines(r.current_asset) }, { lines: [sum("Total current assets", r.current_asset)] },
      { title: "Due within one year", lines: lines(r.current_liability, true) }, { lines: [sum("Total due within one year", r.current_liability, true), { label: "Net current assets", now: now.net_current, before: before.net_current, strong: true }] },
      { title: "Due after one year", lines: lines(r.long_term_liability, true) }, { lines: [{ label: "Net assets", now: now.net_assets, before: before.net_assets, strong: true }] }, { title: "Capital and reserves", lines: lines(r.equity) }, { lines: [sum("Total capital and reserves", r.equity)] }]} /></>;
}
