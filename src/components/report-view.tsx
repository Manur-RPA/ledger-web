import Link from "next/link";
import type { ReactNode } from "react";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { Input, Select } from "@/components/ui/field";
import { num, Table } from "@/components/ui/misc";
import { AGAINST, type Against } from "@/lib/compare";
import { formatPence } from "@/lib/money";
import type { Section } from "@/lib/schemas";

/** Dates, a comparison, download and print. The balance sheet has one date. */
export const ReportBar = ({ from, to, against, single, download, keep = {} }: { from: string; to: string; against?: Against; single?: boolean; download: string; keep?: Record<string, string> }) => (
  <div className="mb-4 flex flex-wrap items-end gap-3 print:hidden"><form className="flex flex-wrap items-end gap-3">{Object.entries(keep).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}{!single && <Input label="From" name="from" type="date" defaultValue={from} required />}<Input label={single ? "As at" : "To"} name="to" type="date" defaultValue={to} required />{against !== undefined && <Select label="Compare with" name="against" defaultValue={against} options={single ? AGAINST.filter(([v]) => v !== "period") : AGAINST} />}<Button variant="outline">Show</Button></form><Button asChild variant="outline"><a href={download} download>Download CSV</a></Button><PrintButton /></div>
);
type Line = { label: string; now: number; before: number; id?: string | null; strong?: boolean; minus?: boolean };
/** Lines of a financial statement. minus shows a cost or debt in brackets, the way accounts are printed. */
export function Statement({ heads, blocks, link }: { heads: string[]; blocks: { title?: string; lines: Line[] }[]; link: (id: string) => string }) {
  const show = (n: number, minus?: boolean) => { const v = minus ? -n : n; return v < 0 ? `(${formatPence(-v)})` : formatPence(v); }, two = heads.length > 1;
  return <Table head={["", ...heads.map((h) => `>${h}`)]}>{blocks.flatMap((b, i): ReactNode[] => [b.title && b.lines.length ? <tr key={`t${i}`}><td colSpan={1 + heads.length} className="pt-4 font-semibold">{b.title}</td></tr> : null, ...b.lines.map((l, j) => <tr key={`${i}-${j}`} className={l.strong ? "bg-head font-semibold" : undefined} data-line={l.label}><td className={l.strong || !b.title ? undefined : "pl-6"}>{l.id ? <Link className="text-brand underline" href={link(l.id)}>{l.label}</Link> : l.label}</td><td className={num}>{show(l.now, l.minus)}</td>{two && <td className={num}>{show(l.before, l.minus)}</td>}</tr>)])}</Table>;
}
export const lines = (s: Section, minus = false): Line[] => s.rows.map((r) => ({ label: r.code ? `${r.code} ${r.name}` : r.name, now: r.amount, before: r.compare, id: r.id, minus }));
