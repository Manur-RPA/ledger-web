"use client";
import { useState } from "react";
import { addAdjustment, recordFiling, startReturn, stepReturn, undoAdjustment } from "@/app/vat-actions";
import { ActionForm } from "@/components/action-form";
import { Foot, NoEnter, Reveal } from "@/components/trade-forms";
import { Button } from "@/components/ui/button";
import { Input, Select, Textarea } from "@/components/ui/field";
import { ADJUSTMENTS, type Account, type AdjustmentKind } from "@/lib/schemas";

export const StartReturn = ({ company, start, end, first }: { company: string; start: string; end: string; first: boolean }) => <ActionForm key={start} action={startReturn} hidden={{ company, ...(first ? {} : { start }) }}>{(busy) => <><div className="flex flex-wrap items-end gap-3"><Input label="First day" name="start" type="date" defaultValue={start} required disabled={!first} /><Input label="Last day" name="end" type="date" defaultValue={end} required /><Button disabled={busy}>Start VAT return</Button></div><p className="mt-2 text-sm text-soft">{first ? "Use the dates HMRC gave you. Later returns follow on from this one." : "Starts the day after the last return, so no day is missed."}</p></>}</ActionForm>;

type At = { company: string; id: string; version: number };
const Step = ({ company, id, version, step, label, variant }: At & { step: string; label: string; variant?: "outline" | "danger" }) => <ActionForm action={stepReturn} hidden={{ company, return: id, version: String(version), step }}>{(busy) => <Button variant={variant} disabled={busy}>{label}</Button>}</ActionForm>;
export const PrepareReturn = (p: At) => <Step {...p} step="prepare" label="Prepare return" />;
export const DeleteReturn = (p: At) => <Step {...p} step="delete" label="Delete period" variant="danger" />;
export const ReopenReturn = (p: At) => <Step {...p} step="reopen" label="Reopen" variant="outline" />;
export const ApproveReturn = ({ company, id, version }: At) => <Reveal label="Approve return">{(close) => <ActionForm action={stepReturn} hidden={{ company, return: id, version: String(version), step: "approve" }}>{(busy) => <><p>This cannot be undone. The figures are fixed, nothing with VAT can be dated in this period, and its months cannot be unlocked. Later corrections go on the next return.</p><Foot busy={busy} label="Approve return" close={close} /></>}</ActionForm>}</Reveal>;
export const RecordFiling = ({ company, id, version }: At) => <ActionForm action={recordFiling} hidden={{ company, return: id, version: String(version) }}>{(busy) => <div className="flex flex-wrap items-end gap-3"><Input label="Date filed" name="date" type="date" required /><Input label="HMRC's receipt reference" name="reference" maxLength={60} required /><Button variant="outline" disabled={busy}>Record filing</Button></div>}</ActionForm>;

const HELP: Record<AdjustmentKind, string> = {
  error: "VAT missed or overclaimed on an earlier return. HMRC wants a record of when it was found, which period it was in and why it happened. Deliberate errors must be reported to HMRC separately.",
  bad_debt_relief: "VAT back on an invoice you wrote off, at least six months after it was due.", unpaid_bill: "VAT to repay on a bill unpaid for six months, or to reclaim once it is paid.",
  other: "Any other VAT that belongs in box 1 or 4. Ask your accountant first.", reported: "Takes VAT out of this return because you told HMRC about it separately. It changes the return but posts nothing.", value: "Changes the value in box 6 or 7, for example for services sold to customers abroad. It posts nothing.",
};
export type Preset = { kind: "bad_debt_relief" | "unpaid_bill"; document: string; number: string; amount: string };
export function AdjustmentForm({ company, accounts, date, preset }: { company: string; accounts: Account[]; date: string; preset?: Preset }) {
  const [kind, setKind] = useState<AdjustmentKind>(preset?.kind ?? "error"), error = kind === "error" || kind === "reported", posts = kind !== "reported" && kind !== "value", boxes: [string, string][] = preset ? [["4", "Box 4: VAT reclaimed"]] : kind === "value" ? [["6", "Box 6: sales"], ["7", "Box 7: purchases"]] : [["1", "Box 1: VAT due on sales"], ["4", "Box 4: VAT reclaimed"]];
  const usable = accounts.filter((a) => a.is_active && !a.is_bank && (!a.system_key || a.system_key === "bad_debts")), start = kind === "bad_debt_relief" ? usable.find((a) => a.system_key === "bad_debts")?.id : undefined, kinds = (Object.entries(ADJUSTMENTS) as [AdjustmentKind, string][]).filter(([k]) => (preset ? k === preset.kind : k !== "bad_debt_relief" && k !== "unpaid_bill"));
  return <ActionForm action={addAdjustment} hidden={{ company, document: preset?.document ?? "", ...(posts ? {} : { account: "" }), ...(error ? {} : { period: "", discovered: "" }) }}>{(busy) => <NoEnter>
    {preset && <p className="mb-3">For {preset.number}.</p>}<div className="grid gap-3 sm:grid-cols-2"><Select label="Type" name="kind" value={kind} onChange={(e) => setKind(e.target.value as AdjustmentKind)} options={kinds} /><Select key={kind} label="Box" name="box" options={boxes} /><Input label="Add to the box (£)" name="amount" inputMode="decimal" defaultValue={preset?.amount} hint="Start with a minus to reduce the box." required /><Input label="Date" name="date" type="date" defaultValue={date} hint="A day in the VAT period it belongs to." required />
      {posts && <Select key={`a${kind}`} label="Other side of the entry" name="account" defaultValue={start ?? ""} options={[["", "Choose an account"], ...usable.map((a): [string, string] => [a.id, `${a.code} ${a.name}`])]} hint={kind === "error" ? "The account the sale or cost belongs to." : undefined} />}{error && <><Input label="Period the error was in" name="period" maxLength={60} placeholder="January to March 2026" required /><Input label="Date it was found" name="discovered" type="date" required /></>}</div>
    <Textarea label="Reason" name="reason" maxLength={500} required wrap="mt-3" /><p className="my-3 text-soft">{HELP[kind]}</p><Button disabled={busy}>Add adjustment</Button></NoEnter>}</ActionForm>;
}
export const UndoAdjustment = ({ company, id }: { company: string; id: string }) => <Reveal label="Undo" danger>{(close) => <ActionForm action={undoAdjustment} onDone={close} hidden={{ company, adjustment: id }}>{(busy) => <><Input label="Reason" name="reason" maxLength={200} required /><Foot busy={busy} label="Undo adjustment" danger close={close} /></>}</ActionForm>}</Reveal>;
