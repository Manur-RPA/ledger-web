"use client";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { approveDraft, deleteAccount, deleteDraft, rejectDraft, reverseJournal, saveAccount, saveJournal, setPeriod, withdrawDraft } from "@/app/ledger-actions";
import { ActionForm } from "@/components/action-form";
import { Button } from "@/components/ui/button";
import { Checkbox, Input, Select } from "@/components/ui/field";
import { formatPence, parsePence } from "@/lib/money";
import type { Result } from "@/lib/errors";
import { MONTH_HINT } from "@/lib/config";
import { CONTROLLED, SUBTYPES, TAX, type Account, type Draft, type Subtype } from "@/lib/schemas";

type Row = { n: number; account: string; note: string; debit: string; credit: string };
const cell = "field block w-full min-h-9 rounded-[4px] border border-line bg-transparent px-2 focus:border-brand max-sm:min-h-11 max-sm:text-base";
const amount = (v: string) => (v.trim() ? parsePence(v) : 0);

/** The totals here are a preview. The database works them out again before anything posts. */
export function JournalEditor({ company, accounts, draft, kind, date, as }: { as?: { save: (f: FormData) => Promise<Result>; hidden: Record<string, string>; extra: ReactNode; button: string; start?: { description: string; lines: Draft["lines"] } }; company: string; accounts: Account[]; draft?: Draft; kind: "manual" | "opening"; date: string }) {
  const next = useRef(1000), blank = (): Row => ({ n: next.current++, account: "", note: "", debit: "", credit: "" }), body = useRef<HTMLTableSectionElement>(null), focus = useRef(false);
  const [rows, setRows] = useState<Row[]>(() => { const l = (draft?.lines ?? as?.start?.lines ?? []).map((x, n) => ({ n, account: x.account_id, note: x.description ?? "", debit: x.debit ? formatPence(x.debit) : "", credit: x.credit ? formatPence(x.credit) : "" })); return [...l, ...Array.from({ length: Math.max(0, 2 - l.length) }, (_, i) => ({ n: 500 + i, account: "", note: "", debit: "", credit: "" }))]; });
  useEffect(() => { if (focus.current) { focus.current = false; body.current?.querySelector<HTMLSelectElement>("tr:last-child select")?.focus(); } }, [rows.length]);
  const set = (n: number, x: Partial<Row>) => setRows((r) => r.map((y) => (y.n === n ? { ...y, ...x } : y))), add = () => { focus.current = true; setRows((r) => [...r, blank()]); };
  const dr = rows.reduce((t, r) => t + (amount(r.debit) ?? 0), 0), cr = rows.reduce((t, r) => t + (amount(r.credit) ?? 0), 0), used = new Set(rows.map((r) => r.account));
  const choices = accounts.filter((a) => used.has(a.id) || (a.is_active && a.system_key !== "opening_balances" && (kind === "opening" || !CONTROLLED.includes(a.system_key ?? "")))), groups = (Object.keys(SUBTYPES) as Subtype[]).map((s) => [SUBTYPES[s], choices.filter((a) => a.subtype === s)] as const).filter(([, l]) => l.length);
  return (
    <ActionForm action={as ? as.save : saveJournal} hidden={{ company, kind, draft: draft?.id ?? "", version: draft ? String(draft.version) : "", lines: JSON.stringify(rows.map(({ account, note, debit, credit }) => ({ account, note, debit, credit }))), ...as?.hidden }}>{(busy) => <div onKeyDown={(e) => { if (e.key === "Enter" && e.target instanceof HTMLInputElement) e.preventDefault(); /* Enter never posts. Only the buttons do. */ }}>
      {as?.extra}
      <div className="mb-4 grid gap-3 sm:grid-cols-[180px_1fr]">{!as && <Input label={kind === "opening" ? "Opening balance date" : "Date"} name="date" type="date" defaultValue={draft?.journal_date ?? date} required />}{kind === "manual" && <Input label="Description" name="description" defaultValue={draft?.description ?? as?.start?.description} maxLength={as ? 250 : 300} required hint={as && MONTH_HINT} wrap={as ? "sm:col-span-2" : undefined} />}</div>
      <div className="overflow-x-auto rounded-xl border border-line"><table className="w-full min-w-[720px] border-collapse text-[14.5px] [&_td]:border-t [&_td]:border-line [&_td]:p-1 [&_th]:bg-head [&_th]:px-3 [&_th]:py-2 [&_th]:text-left [&_th]:text-[13.5px] [&_th]:font-medium [&_th]:text-soft">
        <thead><tr><th className="w-[34%]">Account</th><th>Note</th><th className="w-[15%] !text-right">Debit</th><th className="w-[15%] !text-right">Credit</th><th className="w-20" /></tr></thead>
        <tbody ref={body}>{rows.map((r, i) => <tr key={r.n}>
          <td><select aria-label={`Account, line ${i + 1}`} className={cell} value={r.account} onChange={(e) => set(r.n, { account: e.target.value })}><option value="">Choose</option>{groups.map(([g, l]) => <optgroup key={g} label={g}>{l.map((a) => <option key={a.id} value={a.id}>{a.code} {a.name}{a.is_active ? "" : " (off)"}</option>)}</optgroup>)}</select></td>
          <td><input aria-label={`Note, line ${i + 1}`} className={cell} maxLength={300} value={r.note} onChange={(e) => set(r.n, { note: e.target.value })} /></td>
          {(["debit", "credit"] as const).map((k) => <td key={k}><input aria-label={`${k === "debit" ? "Debit" : "Credit"}, line ${i + 1}`} inputMode="decimal" className={`${cell} text-right`} value={r[k]} aria-invalid={amount(r[k]) === null} onChange={(e) => set(r.n, { [k]: e.target.value })} onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); if (i === rows.length - 1) add(); } }} /></td>)}
          <td className="text-center"><Button type="button" variant="link" aria-label={`Remove line ${i + 1}`} onClick={() => setRows((x) => (x.length > 2 ? x.filter((y) => y.n !== r.n) : x.map((y) => (y.n === r.n ? blank() : y))))}>Remove</Button></td>
        </tr>)}</tbody>
      </table></div>
      <div className="mt-3 flex flex-wrap items-start gap-4"><Button type="button" variant="outline" onClick={add}>Add line</Button><dl className="ml-auto w-full max-w-xs" aria-live="polite">{([["Debits", dr], ["Credits", cr], ["Difference", Math.abs(dr - cr)]] as const).map(([k, v]) => <div key={k} className={`flex justify-between px-3 py-1 ${k === "Difference" ? `total-rule font-semibold ${v ? "text-bad" : "text-good"}` : ""}`}><dt>{k}</dt><dd><span className={k === "Difference" && !v && dr > 0 ? "double-rule" : undefined}>{formatPence(v)}</span></dd></div>)}</dl></div>
      {kind === "manual" && !as && <Input label="Reverse it on (optional)" name="reverse_on" type="date" defaultValue={draft?.reverse_on ?? ""} hint="For a month-end accrual, choose the first day of the next month. The reversal posts at the same time as the journal, with this later date." wrap="mt-4 max-w-md" />}
      <div className="mt-4 flex flex-wrap gap-2.5">{as ? <Button disabled={busy}>{busy ? "Saving…" : as.button}</Button> : <><Button name="intent" value="post" disabled={busy}>{busy ? "Saving…" : kind === "opening" ? "Post opening balances" : "Post journal"}</Button><Button name="intent" value="save" variant="outline" disabled={busy}>Save draft</Button></>}</div>
    </div>}</ActionForm>
  );
}

const target = (company: string, d: Draft) => ({ company, draft: d.id, version: String(d.version), kind: d.kind });
export function DraftActions({ company, draft: d, mine }: { company: string; draft: Draft; mine: boolean }) {
  const [no, setNo] = useState(false), h = target(company, d);
  if (d.status !== "submitted") return <DeleteDraft company={company} draft={d} />;
  return (
    <div className="grid gap-3">
      <div className="flex flex-wrap items-start gap-2.5"><ActionForm action={approveDraft} hidden={h}>{(busy) => <Button disabled={busy}>Approve and post</Button>}</ActionForm><Button variant="danger" onClick={() => setNo(!no)}>Reject…</Button>{mine && <ActionForm action={withdrawDraft} hidden={h}>{(busy) => <Button variant="outline" disabled={busy}>{d.kind === "reversal" ? "Cancel this request" : "Take back to edit"}</Button>}</ActionForm>}</div>
      {no && <ActionForm action={rejectDraft} hidden={h} className="max-w-md">{(busy) => <><Input label="Reason for rejecting" name="reason" maxLength={500} required /><Button variant="danger" className="mt-3" disabled={busy}>Reject journal</Button></>}</ActionForm>}
    </div>
  );
}
export function DeleteDraft({ company, draft }: { company: string; draft: Draft }) {
  const [sure, setSure] = useState(false);
  return sure ? <ActionForm action={deleteDraft} hidden={target(company, draft)}>{(busy) => <span className="flex flex-wrap items-center gap-2">Delete this draft?<Button variant="danger" disabled={busy}>Delete</Button><Button type="button" variant="outline" onClick={() => setSure(false)}>Keep</Button></span>}</ActionForm> : <Button variant="link" onClick={() => setSure(true)}>Delete draft</Button>;
}
export function ReverseForm({ company, journal, date, opening }: { company: string; journal: string; date: string; opening: boolean }) {
  const [open, setOpen] = useState(false);
  if (!open) return <Button variant="danger" onClick={() => setOpen(true)}>Reverse…</Button>;
  return <ActionForm action={reverseJournal} hidden={{ company, journal, ...(opening ? { date } : {}) }} className="my-4 w-full max-w-xl rounded-xl border border-line p-4">{(busy) => <><p className="mb-3">This posts the opposite entry. The original stays on record.</p><div className="grid gap-3 sm:grid-cols-[180px_1fr]">{!opening && <Input label="Reversal date" name="date" type="date" min={date} defaultValue={date} required />}<Input label="Reason" name="reason" maxLength={200} required /></div><div className="mt-3 flex gap-2.5"><Button variant="danger" disabled={busy}>Reverse journal</Button><Button type="button" variant="outline" onClick={() => setOpen(false)}>Cancel</Button></div></>}</ActionForm>;
}
export function AccountForm({ company, account: a, accounts }: { company: string; account?: Account; accounts: Account[] }) {
  const [sub, setSub] = useState<Subtype>(a?.subtype ?? "operating_expense"), type = (s: Subtype) => (s.includes("asset") ? "asset" : s.includes("liability") ? "liability" : s === "equity" ? "equity" : s.includes("income") ? "income" : "expense"), [sure, setSure] = useState(false);
  return (
    <>
      <ActionForm action={saveAccount} hidden={{ company, account: a?.id ?? "", ...(a?.system_key ? { tax: a.tax_behaviour } : {}) }} className="max-w-xl">{(busy) => <>
        <div className="grid gap-3 sm:grid-cols-2"><Input label="Code" name="code" inputMode="numeric" defaultValue={a?.code} hint="3 to 8 digits" required /><Input label="Name" name="name" defaultValue={a?.name} maxLength={80} required />
          <Select label="Type" name="subtype" value={sub} onChange={(e) => setSub(e.target.value as Subtype)} options={Object.entries(SUBTYPES)} /><Select key={type(sub)} label="Sits under (optional)" name="parent" defaultValue={a?.parent_id ?? ""} options={[["", "None"], ...accounts.filter((x) => x.type === type(sub) && x.id !== a?.id).map((x): [string, string] => [x.id, `${x.code} ${x.name}`])]} />
          {!a?.system_key && <Select label="VAT return side" name="tax" defaultValue={a?.tax_behaviour ?? "none"} options={Object.entries(TAX)} hint="Used once VAT returns are available." />}</div>
        <div className="mt-3">{!a ? <Checkbox label="This is a bank or cash account" name="bank" /> : a.system_key ? <><input type="hidden" name="active" value="on" /><p className="text-soft">The system needs this account, so it can&apos;t be switched off or deleted.</p></> : <Checkbox label="Active" name="active" defaultChecked={a.is_active} />}</div><Button className="mt-4" disabled={busy}>Save account</Button></>}</ActionForm>
      {a && !a.system_key && <div className="mt-6">{sure ? <ActionForm action={deleteAccount} hidden={{ company, account: a.id }}>{(busy) => <span className="flex flex-wrap items-center gap-2">Delete this account?<Button variant="danger" disabled={busy}>Delete</Button><Button type="button" variant="outline" onClick={() => setSure(false)}>Keep</Button></span>}</ActionForm> : <Button variant="link" onClick={() => setSure(true)}>Delete account</Button>}</div>}
    </>
  );
}
export function PeriodControls({ company, start, name, status, ended }: { company: string; start: string; name: string; status: "open" | "review" | "locked"; ended: boolean }) {
  const [ask, setAsk] = useState<"" | "locked" | "open">(""), h = { company, start };
  if (ask) return <ActionForm action={setPeriod} hidden={{ ...h, status: ask }} onDone={() => setAsk("")}>{(busy) => <><p className="mb-2 max-w-sm">{ask === "locked" ? `Lock ${name} and everything before it? Nobody will be able to post to those dates.` : `Unlock ${name}? Posting to it will change reports you may already have used.`}</p>{ask === "open" && <Input label="Reason" name="reason" maxLength={500} required wrap="mb-2" />}<span className="flex gap-2"><Button disabled={busy}>{ask === "locked" ? "Lock" : "Unlock"}</Button><Button type="button" variant="outline" onClick={() => setAsk("")}>Cancel</Button></span></>}</ActionForm>;
  if (status === "locked") return <Button variant="link" onClick={() => setAsk("open")}>Unlock…</Button>;
  return <span className="flex flex-wrap items-start gap-3"><ActionForm action={setPeriod} hidden={{ ...h, status: status === "open" ? "review" : "open" }}>{(busy) => <Button variant="link" disabled={busy}>{status === "open" ? "Start review" : "Reopen"}</Button>}</ActionForm>{ended && <Button variant="link" onClick={() => setAsk("locked")}>Lock…</Button>}</span>;
}
export const AutoSelect = ({ label, name, value, options }: { label: string; name: string; value: string; options: [string, string][] }) => <Select label={label} name={name} defaultValue={value} options={options} onChange={(e) => e.currentTarget.form?.requestSubmit()} />;
