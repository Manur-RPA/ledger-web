import Link from "next/link";
import { Empty, num, Table } from "@/components/ui/misc";
import { ukDate } from "@/lib/format";
import { formatPence } from "@/lib/money";
import type { Outstanding } from "@/lib/schemas";

export const OutstandingList = ({ company, items }: { company: string; items: Outstanding[] }) => items.length ? <Table head={["Date", "Entry", ">Money in", ">Money out"]}>{items.map((x) => <tr key={x.id}><td className="whitespace-nowrap">{ukDate(x.entry_date)}</td><td>{x.kind === "journal" ? <Link className="text-brand underline" href={`/c/${company}/journals/${x.id}`}>{x.description}</Link> : x.description}</td><td className={num}>{x.amount > 0 ? formatPence(x.amount) : ""}</td><td className={num}>{x.amount < 0 ? formatPence(-x.amount) : ""}</td></tr>)}</Table> : <Empty>Nothing is outstanding.</Empty>;
