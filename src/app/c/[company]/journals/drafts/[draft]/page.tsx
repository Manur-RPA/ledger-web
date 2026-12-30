import type { Metadata } from "next";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { z } from "zod";
import { DraftActions, JournalEditor } from "@/components/ledger-forms";
import { Lines } from "@/components/ledger-view";
import { Alert, Bar, H2, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today, ukDate, ukTime } from "@/lib/format";
import { getAccounts, report } from "@/lib/ledger";
import { DRAFT_COLUMNS, DRAFT_STATUS, draftRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Journal draft" };
const step = z.object({ id: z.number(), occurred_at: z.string(), actor_name: z.string(), action: z.string(), status: z.string().nullable(), reason: z.string().nullable() });
const STEPS: Record<string, string> = { draft: "Saved as a draft", submitted: "Sent for approval", rejected: "Rejected", posted: "Posted" };
export default async function DraftPage({ params }: { params: Promise<{ company: string; draft: string }> }) {
  const p = await params, { company: c, role, user, db } = await requireCompany(p.company, `journals/drafts/${p.draft}`); if (!z.uuid().safeParse(p.draft).success) notFound();
  const { data, error } = await db.from("journal_drafts").select(DRAFT_COLUMNS).eq("company_id", c.id).eq("id", p.draft).maybeSingle(); if (error) throw new Error("The draft could not be loaded."); if (!data) notFound();
  const d = draftRow.parse(data); if (d.journal_id) redirect(`/c/${c.id}/journals/${d.journal_id}`);
  const [accounts, history] = await Promise.all([getAccounts(db, c.id), report(db, "list_draft_history", { p_draft: d.id }, step)]), edits = role === "owner" || role === "accountant", editing = edits && d.status !== "submitted" && d.kind !== "reversal", mine = [d.created_by, d.updated_by, d.submitted_by].includes(user.id);
  return (
    <>
      <Bar title={d.kind === "reversal" ? "Reversal request" : d.kind === "opening" ? "Opening balances" : "Journal draft"}><Tag tone={d.status === "submitted" ? "pick" : d.status === "rejected" ? "bad" : "info"}>{DRAFT_STATUS[d.status]}</Tag></Bar>
      {d.status === "rejected" && <Alert tone="bad">Rejected: {d.decision_reason}</Alert>}{d.status === "submitted" && mine && c.separate_approver && <Alert>You prepared this, so a different owner or accountant must approve it.</Alert>}
      {editing ? <JournalEditor key={d.version} company={c.id} accounts={accounts} draft={d} kind={d.kind === "opening" ? "opening" : "manual"} date={today()} /> : <><p className="mb-3">{ukDate(d.journal_date)} · {d.description}{d.reverses_id && <> · <Link className="text-brand underline" href={`/c/${c.id}/journals/${d.reverses_id}`}>Original journal</Link></>}{d.reverse_on && <> · Reverses on {ukDate(d.reverse_on)}</>}</p><Lines company={c.id} lines={d.lines} accounts={accounts} /></>}
      {edits && <div className="mt-6"><DraftActions key={d.version} company={c.id} draft={d} mine={mine} /></div>}
      <H2>History</H2><Table head={["When", "Who", "What"]}>{history.map((h) => <tr key={h.id}><td className="whitespace-nowrap">{ukTime(h.occurred_at)}</td><td>{h.actor_name}</td><td>{h.status ? STEPS[h.status] ?? h.status : "Edited"}{h.reason && <span className="text-soft">: {h.reason}</span>}</td></tr>)}</Table>
    </>
  );
}
