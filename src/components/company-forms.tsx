"use client";
import { useState } from "react";
import { changeRole, createCompany, createOrganisation, inviteMember, removeMember, revokeInvitation, updateCompany } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Button } from "@/components/ui/button";
import { Checkbox, Input, Select, Textarea } from "@/components/ui/field";
import { Alert } from "@/components/ui/misc";
import { setApprovalLimit } from "@/app/ledger-actions";
import { setDocumentLimit } from "@/app/trade-actions";
import { formatPence } from "@/lib/money";
import { ROLES, VAT_FEATURES, YEAR_STARTS, type Company, type Role } from "@/lib/schemas";

const roleOptions = Object.entries(ROLES) as [string, string][];

export const OrganisationForm = () => <ActionForm action={createOrganisation} className="grid max-w-md gap-4">{(busy) => <><Input label="Organisation name" name="name" maxLength={120} required hint="Your firm or business. It can hold several companies." /><Button disabled={busy} className="justify-self-start">Continue</Button></>}</ActionForm>;

function Fields({ c }: { c?: Company }) {
  const [vat, setVat] = useState(c?.vat_registered ?? true);
  return (
    <>
      <div className="grid gap-3 sm:grid-cols-2">
        <Input label="Company name" name="name" defaultValue={c?.name} maxLength={120} required />
        <Input label="Company email (optional)" name="email" type="email" defaultValue={c?.email ?? ""} />
        <Select label="Financial year starts" name="yearStart" defaultValue={c ? `${c.year_start_month}-${c.year_start_day}` : "4-1"} options={YEAR_STARTS} />
        <Textarea label="Address (optional)" name="address" defaultValue={c?.address ?? ""} maxLength={500} wrap="sm:col-span-2" />
      </div>
      <div className="mt-3"><Checkbox label="VAT registered" name="vatRegistered" checked={vat} onChange={(e) => setVat(e.target.checked)} /></div>
      {vat && <><Input label="VAT number" name="vatNumber" defaultValue={c?.vat_number ?? ""} wrap="max-w-xs" required /><fieldset className="mt-4"><legend className="font-medium">Does the company use any of these?</legend><p className="text-sm text-soft">The app can&apos;t calculate them yet, so it will block VAT returns for this company.</p>{Object.entries(VAT_FEATURES).map(([k, label]) => <Checkbox key={k} label={label} name="vatFeatures" value={k} defaultChecked={c?.vat_features.some((x) => x === k)} />)}</fieldset></>}
    </>
  );
}
export const NewCompanyForm = ({ organisations }: { organisations: [string, string][] }) => (
  <ActionForm action={createCompany} hidden={organisations.length === 1 ? { organisation: organisations[0]![0] } : {}}>{(busy) => <>{organisations.length > 1 && <Select label="Organisation" name="organisation" options={organisations} wrap="mb-3 max-w-sm" />}<Fields /><Button disabled={busy} className="mt-4">{busy ? "Creating…" : "Create company"}</Button></>}</ActionForm>
);
export const SettingsForm = ({ company }: { company: Company }) => (
  <ActionForm key={company.version} action={updateCompany} hidden={{ company: company.id, version: String(company.version) }}>{(busy) => <><Fields c={company} /><fieldset className="mt-4"><legend className="font-medium">Approvals</legend><Checkbox label="A different person must approve each item" name="separateApprover" defaultChecked={company.separate_approver} /></fieldset><Button disabled={busy} className="mt-4">{busy ? "Saving…" : "Save settings"}</Button></>}</ActionForm>
);

export function InvitePerson({ company }: { company: string }) {
  const [made, setMade] = useState<Record<string, string> | null>(null), [copied, setCopied] = useState(false);
  return (
    <>
      <ActionForm action={inviteMember} hidden={{ company }} className="grid items-end gap-3 sm:grid-cols-[2fr_1fr_auto] [&>[role]]:sm:col-span-3" onDone={(r) => { setMade(r.data ?? null); setCopied(false); }}>{(busy) => <><Input label="Email" name="email" type="email" required /><Select label="Role" name="role" defaultValue="bookkeeper" options={roleOptions} /><Button disabled={busy}>Create invitation</Button></>}</ActionForm>
      {made?.link && <Alert><p>{made.emailed === "yes" ? <>We emailed this link to <strong>{made.email}</strong>.</> : <>{made.emailed === "no" && "The email could not be sent. "}Send this link to <strong>{made.email}</strong>.</>} It works once, for that address only, for 7 days. It won&apos;t be shown again.</p><p className="my-2 break-all rounded border border-line bg-bg p-2 text-sm" data-testid="invite-link">{made.link}</p><Button variant="outline" onClick={() => navigator.clipboard.writeText(made.link!).then(() => setCopied(true), () => setCopied(false))}>{copied ? "Copied" : "Copy link"}</Button></Alert>}
    </>
  );
}
export const CancelInvitation = ({ company, id }: { company: string; id: string }) => <ActionForm action={revokeInvitation} hidden={{ company, invitation: id }}>{(busy) => <Button variant="link" disabled={busy}>Cancel</Button>}</ActionForm>;

export function MemberControls({ company, user, name, role }: { company: string; user: string; name: string; role: Role }) {
  const [sure, setSure] = useState(false);
  return (
    <div className="grid gap-2">
      <ActionForm key={role} action={changeRole} hidden={{ company, user }} className="flex flex-wrap items-end gap-2">{(busy) => <><Select label={`Role for ${name}`} name="role" defaultValue={role} options={roleOptions} /><Button variant="outline" disabled={busy}>Save role</Button></>}</ActionForm>
      {sure ? <ActionForm action={removeMember} hidden={{ company, user }}>{(busy) => <span className="flex flex-wrap items-center gap-2">Remove {name}&apos;s access?<Button variant="danger" disabled={busy}>Remove</Button><Button type="button" variant="outline" onClick={() => setSure(false)}>Keep</Button></span>}</ActionForm> : <Button variant="link" className="justify-self-start" onClick={() => setSure(true)}>Remove access</Button>}
    </div>
  );
}

export const ApprovalLimitForm = ({ company: c }: { company: Company }) => (
  <ActionForm key={c.version} action={setApprovalLimit} hidden={{ company: c.id, version: String(c.version) }}>{(busy) => <><p className="mb-3 text-soft">Journals of this amount or more wait for approval before they post. Enter 0 for every journal. Leave it empty if none need approval.</p><Input label="Journal approval needed from (£)" name="limit" inputMode="decimal" defaultValue={c.journal_approval_limit === null ? "" : formatPence(c.journal_approval_limit)} wrap="max-w-xs" /><Button disabled={busy} className="mt-4">Save approval limit</Button></>}</ActionForm>
);
export const DocumentLimitForm = ({ company: c }: { company: Company }) => (
  <ActionForm key={c.version} action={setDocumentLimit} hidden={{ company: c.id, version: String(c.version) }}>{(busy) => <><p className="mb-3 text-soft">Invoices, bills, credit notes and expenses of this amount or more wait for an owner or accountant to approve them. Enter 0 for all. Leave it empty if none need approval.</p><Input label="Document approval needed from (£)" name="limit" inputMode="decimal" defaultValue={c.document_approval_limit === null ? "" : formatPence(c.document_approval_limit)} wrap="max-w-xs" /><Button disabled={busy} className="mt-4">Save document limit</Button></>}</ActionForm>
);
