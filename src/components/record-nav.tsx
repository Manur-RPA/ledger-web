import Link from "next/link";
import { z } from "zod";
import { Button } from "@/components/ui/button";
import type { Db } from "@/lib/ledger";
import { single } from "@/lib/reports";

type Kind = "document" | "payment" | "journal" | "customer" | "supplier" | "item" | "quote";
/** Previous, All and Next, in the same order as the list. */
export async function RecordNav({ db, company, kind, id, list, all, open = list }: { db: Db; company: string; kind: Kind; id: string; list: string; all: string; open?: string }) {
  const r = await single(db, "neighbours", { p_company: company, p_kind: kind, p_record: id }, z.object({ previous: z.uuid().nullable(), next: z.uuid().nullable() })), base = `/c/${company}`;
  const step = (to: string | null, label: string) => (to ? <Button asChild variant="outline"><Link href={`${base}/${open}/${to}`}>{label}</Link></Button> : <Button type="button" variant="outline" disabled>{label}</Button>);
  return <nav aria-label={all} className="mb-4 flex flex-wrap gap-2 sm:-mt-14 sm:ml-auto sm:w-fit print:hidden">{step(r.previous, "Previous")}<Button asChild variant="outline"><Link href={`${base}/${list}`}>{all}</Link></Button>{step(r.next, "Next")}</nav>;
}
