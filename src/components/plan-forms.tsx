"use client";
import { useState } from "react";
import { deleteQuote, deleteRepeat, quoteToInvoice, runRepeats, saveQuote, saveRepeat, setQuoteStatus, setRepeatStatus, skipRepeat } from "@/app/plan-actions";
import { ActionForm } from "@/components/action-form";
import { JournalEditor } from "@/components/ledger-forms";
import { DocumentEditor, Foot, Reveal, type DocStart } from "@/components/trade-forms";
import { Button } from "@/components/ui/button";
import { Checkbox, Input, Select, Textarea } from "@/components/ui/field";
import { MONTH_HINT } from "@/lib/config";
import type { Account, Draft, ItemChoice, Quote, Repeat, RepeatKind, Term, VatCode } from "@/lib/schemas";

type Lists = { company: string; accounts: Account[]; contacts: { id: string; name: string }[]; vat: VatCode[]; items: ItemChoice[]; terms: Term[]; today: string };
const later = (d: string, n: number) => new Date(Date.parse(d) + n * 86_400_000).toISOString().slice(0, 10);

/* ---------- quotes ---------- */
export function QuoteEditor({ quote: q, contact, ...x }: Lists & { quote?: Quote; contact?: string }) {
  const start: DocStart = q ? { ...q, doc_date: q.quote_date, terms_days: q.terms_days === null ? "" : String(q.terms_days) } : { contact_id: contact || null };
  return <DocumentEditor {...x} type="invoice" canExceed={false} start={start} as={{ save: saveQuote, hidden: { quote: q?.id ?? "", version: q ? String(q.version) : "" }, date: "Quote date", notes: "Notes (shown on the quote)", buttons: [["send", "Save as sent"], ["save", "Save draft"]],
    beside: <Input label="Valid until" name="expires_on" type="date" defaultValue={q?.expires_on ?? later(x.today, 30)} required /> }} />;
}
const at = (company: string, q: Quote) => ({ company, quote: q.id, version: String(q.version) });
const Move = ({ company, quote, to, label, outline }: { company: string; quote: Quote; to: Quote["status"]; label: string; outline?: boolean }) => <ActionForm action={setQuoteStatus} hidden={{ ...at(company, quote), status: to }}>{(busy) => <Button variant={outline ? "outline" : "default"} disabled={busy}>{label}</Button>}</ActionForm>;
export function QuoteActions({ company, quote: q, today, free }: { company: string; quote: Quote; today: string; free: boolean }) {
  const [sure, setSure] = useState(false);
  if (q.status === "draft") return sure ? <ActionForm action={deleteQuote} hidden={at(company, q)}>{(busy) => <span className="flex flex-wrap items-center gap-2">Delete this draft?<Button variant="danger" disabled={busy}>Delete</Button><Button type="button" variant="outline" onClick={() => setSure(false)}>Keep</Button></span>}</ActionForm> : <Button variant="link" onClick={() => setSure(true)}>Delete draft</Button>;
  if (!free) return null;
  return <div className="flex flex-wrap items-start gap-2.5">
    {q.status !== "declined" && <Reveal label="Make invoice">{(close) => <ActionForm action={quoteToInvoice} hidden={at(company, q)}>{(busy) => <><p className="mb-3">This makes a draft invoice for you to check. Nothing is posted until you approve it.</p><Input label="Invoice date" name="date" type="date" defaultValue={today} required wrap="max-w-[180px]" /><Foot busy={busy} label="Make draft invoice" close={close} /></>}</ActionForm>}</Reveal>}
    {q.status === "sent" && <><Move company={company} quote={q} to="accepted" label="Customer accepted" outline /><Reveal label="Customer declined">{(close) => <ActionForm action={setQuoteStatus} onDone={close} hidden={{ ...at(company, q), status: "declined" }}>{(busy) => <><Textarea label="Why (optional)" name="note" maxLength={500} /><Foot busy={busy} label="Mark as declined" close={close} /></>}</ActionForm>}</Reveal><Move company={company} quote={q} to="draft" label="Take back to edit" outline /></>}
    {(q.status === "accepted" || q.status === "declined") && <Move company={company} quote={q} to="sent" label="Undo the answer" outline />}
  </div>;
}

/* ---------- repeating entries ---------- */
function Timing({ kind, repeat: r, next, name }: { kind: RepeatKind; repeat?: Repeat; next: string; name?: string }) {
  const [unit, setUnit] = useState<string>(r?.unit ?? "month");
  return <fieldset className="mb-5 rounded-md border border-line p-4"><legend className="px-1 font-medium">When</legend><div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4"><Input label="Name for this" name="name" defaultValue={r?.name ?? name} maxLength={120} required wrap="lg:col-span-4" hint="Only you see this. For example, Office rent." />
    <Input label="Every" name="every" inputMode="numeric" defaultValue={r?.every ?? 1} required /><Select label="Unit" name="unit" value={unit} onChange={(e) => setUnit(e.target.value)} options={[["week", "Weeks"], ["month", "Months"], ["year", "Years"]]} /><Input label="Next date" name="next_date" type="date" defaultValue={r?.next_date ?? next} required /><Input label="Last date (optional)" name="last_date" type="date" defaultValue={r?.last_date ?? ""} /></div>
    {unit !== "week" && <div className="mt-2"><Checkbox label="Always on the last day of the month" name="month_end" defaultChecked={r?.month_end} /></div>}{kind === "journal" && <Checkbox label="Reverse each one on the first day of the next month" name="reverse_next_month" defaultChecked={r?.reverse_next_month} />}</fieldset>;
}
export function RepeatEditor({ kind, repeat: r, document: start, journal, name, ...x }: Lists & { kind: RepeatKind; repeat?: Repeat; document?: DocStart; journal?: { description: string; lines: Draft["lines"] }; name?: string }) {
  const hidden = { repeat: r?.id ?? "", version: r ? String(r.version) : "", repeats: kind }, extra = <Timing kind={kind} repeat={r} next={x.today} name={name} />, button = r ? "Save changes" : "Start repeating";
  if (kind === "journal") return <JournalEditor company={x.company} accounts={x.accounts} kind="manual" date={x.today} as={{ save: saveRepeat, hidden, extra, button, start: journal }} />;
  return <DocumentEditor {...x} type={kind} canExceed={false} start={start} as={{ save: saveRepeat, hidden, date: null, extra: <>{extra}<p className="mb-3 text-sm text-soft">{MONTH_HINT} It works in descriptions and notes.</p></>, buttons: [["save", button]], notes: "Notes" }} />;
}
export const RunRepeats = ({ company, repeat, label }: { company: string; repeat?: string; label: string }) => <ActionForm action={runRepeats} hidden={{ company, repeat: repeat ?? "" }}>{(busy) => <Button disabled={busy}>{busy ? "Making drafts…" : label}</Button>}</ActionForm>;
export function RepeatActions({ company, repeat: r, used, next }: { company: string; repeat: Repeat; used: boolean; next: string }) {
  const h = { company, repeat: r.id, version: String(r.version) }, [sure, setSure] = useState(false), to = (status: string, label: string, danger = false) => <ActionForm action={setRepeatStatus} hidden={{ ...h, status }}>{(busy) => <Button variant={danger ? "danger" : "outline"} disabled={busy}>{label}</Button>}</ActionForm>;
  return <div className="flex flex-wrap items-start gap-2.5">{r.status === "active" && <><ActionForm action={skipRepeat} hidden={h}>{(busy) => <Button variant="outline" disabled={busy}>Skip {next}</Button>}</ActionForm>{to("paused", "Pause")}</>}{r.status === "paused" && to("active", "Start again")}{r.status !== "ended" && to("ended", "End it", true)}
    {!used && (sure ? <ActionForm action={deleteRepeat} hidden={h}>{(busy) => <span className="flex flex-wrap items-center gap-2">Delete this?<Button variant="danger" disabled={busy}>Delete</Button><Button type="button" variant="outline" onClick={() => setSure(false)}>Keep</Button></span>}</ActionForm> : <Button variant="link" onClick={() => setSure(true)}>Delete</Button>)}</div>;
}
