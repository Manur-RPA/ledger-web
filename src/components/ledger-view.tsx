import Link from "next/link";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { num, Table } from "@/components/ui/misc";
import { formatPence } from "@/lib/money";
import type { Account } from "@/lib/schemas";

export function Lines({ company, lines, accounts }: { company: string; lines: { account_id: string; description: string | null; debit: number; credit: number }[]; accounts: Account[] }) {
  const by = new Map(accounts.map((a) => [a.id, a])), sum = (k: "debit" | "credit") => formatPence(lines.reduce((t, l) => t + l[k], 0));
  return <Table head={["Account", "Note", ">Debit", ">Credit"]}>{lines.map((l, i) => { const a = by.get(l.account_id); return <tr key={i}><td>{a ? <Link className="text-brand underline" href={`/c/${company}/accounts/${a.id}`}>{a.code} {a.name}</Link> : "Unknown"}</td><td>{l.description}</td><td className={num}>{l.debit ? formatPence(l.debit) : ""}</td><td className={num}>{l.credit ? formatPence(l.credit) : ""}</td></tr>; })}<tr className="bg-head font-semibold"><td colSpan={2}>Total</td><td className={num}>{sum("debit")}</td><td className={num}>{sum("credit")}</td></tr></Table>;
}
export const DateRange = ({ from, to, single }: { from: string; to: string; single?: boolean }) => <form className="mb-4 flex flex-wrap items-end gap-3">{!single && <Input label="From" name="from" type="date" defaultValue={from} required />}<Input label={single ? "As at" : "To"} name="to" type="date" defaultValue={to} required /><Button variant="outline">Show</Button></form>;
