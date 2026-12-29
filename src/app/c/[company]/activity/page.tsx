import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Button } from "@/components/ui/button";
import { H1, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { actionName, changes, ukTime } from "@/lib/format";
import { auditRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Activity" };
const SIZE = 50;
export default async function Activity({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Promise<{ before?: string | string[] }> }) {
  const { company, role, db } = await requireCompany((await params).company, "activity"); if (role !== "owner" && role !== "accountant") notFound();
  const before = z.coerce.number().int().positive().safeParse((await searchParams).before);
  const { data, error } = await db.schema("api").rpc("list_audit_events", { p_company: company.id, p_before: before.success ? before.data : null, p_limit: SIZE + 1 });
  if (error) throw new Error("The activity could not be loaded.");
  const all = z.array(auditRow).parse(data), rows = all.slice(0, SIZE), last = rows.at(-1);
  return <><H1>Activity</H1><p className="mb-4 text-soft">Every change to this company. Nobody can edit or delete these records.</p><Table head={["When", "Who", "Action", "Details"]}>{rows.map((e) => <tr key={e.id}><td className="whitespace-nowrap">{ukTime(e.occurred_at)}</td><td>{e.actor_name}</td><td>{actionName(e)}</td><td>{e.subject && <div>{e.subject}</div>}{changes(e).map((x) => <div key={x} className="text-soft">{x}</div>)}{e.reason && <div className="text-soft">Reason: {e.reason}</div>}</td></tr>)}</Table>{all.length > SIZE && last && <Button asChild variant="outline" className="mt-4"><Link href={`?before=${last.id}`}>Older activity</Link></Button>}{before.success && <Button asChild variant="link" className="ml-4 mt-4"><Link href="?">Newest activity</Link></Button>}</>;
}
