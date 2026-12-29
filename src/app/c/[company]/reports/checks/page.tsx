import type { Metadata } from "next";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert, H1, H2, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { range, report, type Query } from "@/lib/ledger";
import { checkRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Checks and export" };
export default async function Checks({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "reports/checks"), rows = await report(db, "check_books", { p_company: c.id }, checkRow), bad = rows.filter((r) => !r.passed), d = range(c, await searchParams);
  return <><H1>Checks and export</H1>{bad.length ? <Alert tone="bad">{bad.length} of {rows.length} checks failed. Stop posting and report this.</Alert> : <Alert tone="good">All {rows.length} checks pass.</Alert>}<Table head={["Check", "Result", "Detail"]}>{rows.map((r) => <tr key={r.name}><td>{r.name}</td><td><Tag tone={r.passed ? "good" : "bad"}>{r.passed ? "Pass" : "Fail"}</Tag></td><td>{r.detail}</td></tr>)}</Table>
    {(role === "owner" || role === "accountant") && <><H2>Export the ledger</H2><p className="mb-3 text-soft">Every entry between two dates, with its VAT. The CSV file opens in Excel.</p><form action={`/c/${c.id}/download/ledger`} className="flex flex-wrap items-end gap-3"><Input label="From" name="from" type="date" defaultValue={d.from} required /><Input label="To" name="to" type="date" defaultValue={d.to} required /><Button variant="outline">Download ledger</Button></form></>}</>;
}
