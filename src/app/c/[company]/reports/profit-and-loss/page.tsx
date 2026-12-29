import type { Metadata } from "next";
import { lines, ReportBar, Statement } from "@/components/report-view";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukDate } from "@/lib/format";
import type { Query } from "@/lib/ledger";
import { chosen, loadProfit } from "@/lib/reports";

export const metadata: Metadata = { title: "Profit and loss" };
export default async function ProfitAndLoss({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, db } = await requireCompany((await params).company, "reports/profit-and-loss"), d = chosen(c, await searchParams), r = await loadProfit(db, c, d), { now, before } = r.headline, q = new URLSearchParams({ from: d.from, to: d.to, against: d.against }), name = (x: { from: string; to: string }) => `${ukDate(x.from)} to ${ukDate(x.to)}`;
  return <><H1>Profit and loss</H1><p className="mb-3 text-soft">{c.name}, {name(d)}. Amounts in pounds. Costs and losses are in brackets.</p><ReportBar {...d} download={`/c/${c.id}/download/profit-and-loss?${q}`} />
    <Statement heads={[name(d), ...(d.before ? [name(d.before)] : [])]} link={(id) => `/c/${c.id}/accounts/${id}?${new URLSearchParams({ from: d.from, to: d.to })}`} blocks={[
      { title: "Income", lines: lines(r.income) }, { lines: [{ label: "Total income", now: r.income.total, before: r.income.compare, strong: true }] },
      { title: "Cost of sales", lines: lines(r.cost_of_sales, true) }, { lines: [{ label: "Gross profit", now: now.gross, before: before.gross, strong: true }] },
      { title: "Other income", lines: lines(r.other_income) }, { title: "Running costs", lines: lines(r.operating_expense, true) }, { title: "Other costs", lines: lines(r.other_expense, true) },
      { lines: [{ label: now.profit < 0 ? "Net loss" : "Net profit", now: now.profit, before: before.profit, strong: true }] }]} /></>;
}
