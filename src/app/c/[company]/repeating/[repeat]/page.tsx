import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { RepeatActions, RepeatEditor, RunRepeats } from "@/components/plan-forms";
import { State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar, H2, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { one, type Query } from "@/lib/ledger";
import { money } from "@/lib/money";
import { editorLists } from "@/lib/plans";
import { DOCS, everyText, REPEAT_COLUMNS, REPEATS, repeatDocument, repeatJournal, repeatRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Repeating entry" };
const run = z.object({ id: z.uuid(), run_date: z.string(), skipped: z.boolean(), document_id: z.uuid().nullable(), draft_id: z.uuid().nullable() });
export default async function RepeatPage({ params, searchParams }: { params: Promise<{ company: string; repeat: string }>; searchParams: Query }) {
  const p = await params, { company: c, role, db } = await requireCompany(p.company, `repeating/${p.repeat}`); if (!z.uuid().safeParse(p.repeat).success) notFound();
  const { data, error } = await db.from("repeats").select(REPEAT_COLUMNS).eq("company_id", c.id).eq("id", p.repeat).maybeSingle(); if (error) throw new Error("The repeating entry could not be loaded."); if (!data) notFound(); const r = repeatRow.parse(data), base = `/c/${c.id}`, books = role === "owner" || role === "accountant", edits = r.kind === "journal" ? books : role !== "readonly";
  const [lists, got] = await Promise.all([edits ? editorLists(db, c.id, r.kind === "bill" ? "purchases" : "sales", r.contact_id) : null, db.from("repeat_runs").select("id,run_date,skipped,document_id,draft_id").eq("company_id", c.id).eq("repeat_id", r.id).order("run_date", { ascending: false }).limit(60)]); if (got.error) throw new Error("The repeating entry could not be loaded."); const runs = z.array(run).parse(got.data), due = r.status === "active" && r.next_date <= today();
  const doc = r.kind === "journal" ? undefined : repeatDocument.parse(r.details), journal = r.kind === "journal" ? repeatJournal.parse(r.details) : undefined;
  return <><Bar title={<>{r.name} <State state={r.status} /></>}><Button asChild variant="outline"><Link href={`${base}/repeating`}>All repeating entries</Link></Button></Bar>{one((await searchParams).saved) && <Alert tone="good">Saved.</Alert>}
    <p className="mb-4">{REPEATS[r.kind]} for {money(r.total)}. {everyText(r)}{r.status !== "ended" && `. Next: ${ukDate(r.next_date)}`}{r.last_date && `. Last date: ${ukDate(r.last_date)}`}{r.reverse_next_month && ". Each one reverses on the first day of the next month"}.</p>
    {edits && due && <div className="mb-4"><RunRepeats company={c.id} repeat={r.id} label="Make the draft now" /></div>}{edits && <div className="mb-6"><RepeatActions key={r.version} company={c.id} repeat={r} used={runs.length > 0} next={ukDate(r.next_date)} /></div>}
    {lists && <><H2>Details</H2><p className="mb-3 text-soft">Changes apply to the next ones. Drafts already made stay as they are.</p><RepeatEditor key={r.version} {...lists} kind={r.kind} repeat={r} document={doc && { ...doc, contact_id: r.contact_id, terms_days: doc.terms_days ?? "" }} journal={journal} /></>}
    <H2>Made so far</H2>{runs.length ? <Table head={["Date", "What"]}>{runs.map((x) => <tr key={x.id}><td>{ukDate(x.run_date)}</td><td>{x.skipped ? "Skipped" : x.document_id && r.kind !== "journal" ? <Link className="text-brand underline" href={`${base}/${DOCS[r.kind].slug}/${x.document_id}`}>Open {r.kind}</Link> : x.draft_id ? <Link className="text-brand underline" href={`${base}/journals/drafts/${x.draft_id}`}>Open journal</Link> : "The draft was deleted"}</td></tr>)}</Table> : <p className="text-soft">None yet.</p>}</>;
}
