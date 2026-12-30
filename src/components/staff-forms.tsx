"use client";
import { useState } from "react";
import { endLicence, setLicence } from "@/app/staff-actions";
import { ActionForm } from "@/components/action-form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import type { StaffRow } from "@/lib/schemas";

export function LicenceForm({ c, year }: { c: StaffRow; year: string }) {
  const [open, setOpen] = useState<"" | "set" | "end">("");
  if (open === "end") return <ActionForm action={endLicence} hidden={{ company: c.id }} onDone={() => setOpen("")}>{(busy) => <span className="grid gap-2">Every live key of {c.name} stops at once.<span className="flex gap-2"><Button variant="danger" disabled={busy}>End licence</Button><Button type="button" variant="outline" onClick={() => setOpen("")}>Keep it</Button></span></span>}</ActionForm>;
  if (open === "set") return <ActionForm action={setLicence} hidden={{ company: c.id }} className="grid min-w-[250px] gap-3" onDone={() => setOpen("")}>{(busy) => <><Input label="Works until" name="ends_on" type="date" defaultValue={c.active && c.ends_on ? c.ends_on : year} required /><div className="grid grid-cols-2 gap-3"><Input label="Requests a minute" name="per_minute" inputMode="numeric" defaultValue={c.per_minute ?? 120} required /><Input label="Requests a day" name="per_day" inputMode="numeric" defaultValue={c.per_day ?? 10000} required /></div><Input label="Private note (optional)" name="note" maxLength={200} defaultValue={c.note ?? ""} hint="Such as an order number. The customer never sees it." /><span className="flex gap-2"><Button disabled={busy}>{busy ? "Saving…" : "Save licence"}</Button><Button type="button" variant="outline" onClick={() => setOpen("")}>Cancel</Button></span></>}</ActionForm>;
  return <span className="flex gap-4 whitespace-nowrap"><Button variant="link" type="button" onClick={() => setOpen("set")}>{c.active ? "Change" : "Give a licence"}<span className="sr-only"> for {c.name}</span></Button>{c.active && <Button variant="link" type="button" onClick={() => setOpen("end")}>End<span className="sr-only"> for {c.name}</span></Button>}</span>;
}
