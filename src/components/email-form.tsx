"use client";
import { emailRecord } from "@/app/email-actions";
import { ActionForm } from "@/components/action-form";
import { Foot, Reveal } from "@/components/trade-forms";
import { Input, Textarea } from "@/components/ui/field";
import type { EmailKind } from "@/lib/schemas";

const LABEL = { invoice: "Email invoice", credit_note: "Email credit note", quote: "Email quote", reminder: "Send a reminder" };
export const EmailForm = ({ company, record, kind, to }: { company: string; record: string; kind: EmailKind; to: string }) => <Reveal label={LABEL[kind]}>{(close) => <ActionForm action={emailRecord} onDone={close} hidden={{ company, record, kind }}>{(busy) => <><div className="grid gap-3"><Input label="Send to" name="to" type="email" defaultValue={to} required /><Textarea label="Your message (optional)" name="message" maxLength={1000} hint={kind === "reminder" ? "Leave this empty to send a short, friendly reminder with the amount still to pay." : "Leave this empty to use a short, polite one. The details are added below it, and the PDF is attached."} /></div><Foot busy={busy} label={busy ? "Sending…" : "Send"} close={close} /></>}</ActionForm>}</Reveal>;
