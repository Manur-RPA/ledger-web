import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { ReverseForm } from "@/components/ledger-forms";
import { Lines } from "@/components/ledger-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar } from "@/components/ui/misc";
import { Attachments } from "@/components/attachments";
import { RecordNav } from "@/components/record-nav";
import { requireCompany } from "@/lib/auth";
import { ukDate, ukTime } from "@/lib/format";
import { getAccounts } from "@/lib/ledger";
import { DOCS, SOURCES, sourceSchema, type DocType } from "@/lib/schemas";

export const metadata: Metadata = { title: "Journal" };
const row = z.object({ id: z.uuid(), number: z.number(), journal_date: z.string(), source_type: sourceSchema, source_id: z.uuid(), description: z.string(), reverses_id: z.uuid().nullable(), created_by: z.uuid(), posted_by: z.uuid(), posted_at: z.string() });
const line = z.object({ account_id: z.uuid(), description: z.string().nullable(), debit: z.number(), credit: z.number() }), link = z.object({ id: z.uuid(), number: z.number() });
export default async function JournalPage({ params }: { params: Promise<{ company: string; journal: string }> }) {
  const p = await params, { company: c, role, user, db } = await requireCompany(p.company, `journals/${p.journal}`); if (!z.uuid().safeParse(p.journal).success) notFound();
  const { data, error } = await db.from("journals").select("id,number,journal_date,source_type,source_id,description,reverses_id,created_by,posted_by,posted_at").eq("company_id", c.id).eq("id", p.journal).maybeSingle(); if (error) throw new Error("The journal could not be loaded."); if (!data) notFound(); const j = row.parse(data);
  const [accounts, lines, people, back, waiting, original] = await Promise.all([getAccounts(db, c.id), db.from("journal_lines").select("account_id,description,debit,credit").eq("company_id", c.id).eq("journal_id", j.id).order("line_no"), db.from("profiles").select("id,full_name,email").in("id", [...new Set([j.created_by, j.posted_by])]),
    db.from("journals").select("id,number").eq("company_id", c.id).eq("reverses_id", j.id).maybeSingle(), db.from("journal_drafts").select("id").eq("company_id", c.id).eq("reverses_id", j.id).eq("status", "submitted").maybeSingle(), j.reverses_id ? db.from("journals").select("id,number").eq("company_id", c.id).eq("id", j.reverses_id).maybeSingle() : null]);
  if (lines.error || people.error || back.error || waiting.error) throw new Error("The journal could not be loaded.");
  const own = ["manual", "opening", "transfer"].includes(j.source_type), matched = await db.from("bank_match_entries").select("match_id,account_id").eq("company_id", c.id).eq("journal_id", j.id).eq("active", "true"), bankLines = matched.data?.length ? await db.from("bank_match_lines").select("match_id,account_id,line_id").eq("company_id", c.id).in("match_id", matched.data.map((x) => String(x.match_id))) : null, paid = ["payment", "refund", "write_off"].includes(j.source_type), opened = j.source_type === "opening_item" ? await db.from("documents").select("type").eq("company_id", c.id).eq("id", j.source_id).maybeSingle() : null, docType = (j.source_type in DOCS ? j.source_type : opened?.data?.type) as DocType | undefined;
  const source = docType ? `${DOCS[docType].slug}/${j.source_id}` : paid || opened ? `payments/${j.source_id}` : null;
  const names = new Map(z.array(z.object({ id: z.uuid(), full_name: z.string().nullable(), email: z.string() })).parse(people.data).map((x) => [x.id, x.full_name ?? x.email])), name = (x: string) => names.get(x) ?? "a former user", base = `/c/${c.id}/journals`, reversed = back.data && link.parse(back.data), from = original?.data && link.parse(original.data);
  return (
    <>
      <RecordNav db={db} company={c.id} kind="journal" id={j.id} list="journals" all="All journals" />
      <Bar title={`Journal ${j.number}`}>{j.source_type === "manual" && !j.reverses_id && (role === "owner" || role === "accountant") && <Button asChild variant="outline"><Link href={`/c/${c.id}/repeating/new?kind=journal&from=${j.id}`}>Repeat this</Link></Button>}{own && (role === "owner" || role === "accountant") && !reversed && !j.reverses_id && !waiting.data && <ReverseForm company={c.id} journal={j.id} date={j.journal_date} opening={j.source_type === "opening"} />}</Bar>
      {reversed && <Alert tone="bad">Reversed by <Link className="underline" href={`${base}/${reversed.id}`}>journal {reversed.number}</Link>.</Alert>}{from && <Alert>This reverses <Link className="underline" href={`${base}/${from.id}`}>journal {from.number}</Link>.</Alert>}{bankLines?.data?.map((x) => <Alert key={String(x.line_id)}>Matched to a <Link className="underline" href={`/c/${c.id}/bank/${x.account_id}/lines/${x.line_id}`}>bank statement line</Link>.</Alert>)}{waiting.data && <Alert>A <Link className="underline" href={`${base}/drafts/${waiting.data.id}`}>reversal</Link> is waiting for approval.</Alert>}
      <dl className="mb-4 grid gap-3 sm:grid-cols-4">{[["Date", ukDate(j.journal_date)], ["Source", source ? <Link key="s" className="text-brand underline" href={`/c/${c.id}/${source}`}>{SOURCES[j.source_type]}</Link> : SOURCES[j.source_type]], ["Prepared by", name(j.created_by)], ["Posted by", `${name(j.posted_by)}, ${ukTime(j.posted_at)}`]].map(([k, v]) => <div key={String(k)}><dt className="text-sm text-soft">{k}</dt><dd>{v}</dd></div>)}</dl><p className="mb-3">{j.description}</p>
      <Lines company={c.id} lines={z.array(line).parse(lines.data)} accounts={accounts} />
      <Attachments db={db} company={c.id} kind="journal" record={j.id} role={role} user={user.id} />
    </>
  );
}
