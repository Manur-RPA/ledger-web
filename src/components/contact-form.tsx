"use client";
import { useState } from "react";
import { sendMessage } from "@/app/email-actions";
import { ActionForm } from "@/components/action-form";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";

export function ContactForm() {
  const [done, setDone] = useState(""); if (done) return <p role="status" className="opens text-lg"><span className="double-rule pb-0.5">{done}</span></p>;
  return <ActionForm action={sendMessage} onDone={(r) => setDone(r.message ?? "Sent.")} className="card grid max-w-xl gap-4 p-6 sm:p-8">{(busy) => <><Input label="Your name" name="name" autoComplete="name" maxLength={120} required /><Input label="Email" name="email" type="email" autoComplete="email" required /><Textarea label="Message" name="message" rows={7} maxLength={3000} required hint="Please don't include bank details, passwords or anyone's private information." /><div aria-hidden className="absolute -left-[9999px]"><label>Leave this empty<input name="website" tabIndex={-1} autoComplete="off" /></label></div><Button variant="next" disabled={busy} className="justify-self-start">{busy ? "Sending…" : "Send message"}</Button></>}</ActionForm>;
}
