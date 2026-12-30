"use client";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { removeAttachment } from "@/app/list-actions";
import { ActionForm } from "@/components/action-form";
import { useEarlyFile } from "@/components/use-early-file";
import { Foot, Reveal } from "@/components/trade-forms";
import { Input } from "@/components/ui/field";
import { Alert } from "@/components/ui/misc";
import type { AttachmentKind } from "@/lib/schemas";
import { ACCEPT, sendFiles } from "@/lib/upload";

export function AddFiles({ company, kind, record }: { company: string; kind: AttachmentKind; record: string }) {
  const router = useRouter(), [busy, setBusy] = useState(false), [failed, setFailed] = useState<string[]>([]), input = useEarlyFile((f) => void send([...f]));
  async function send(files: File[]) { if (!files.length) return; setBusy(true); setFailed(await sendFiles(company, kind, record, files)); setBusy(false); if (input.current) input.current.value = ""; router.refresh(); }
  return <div className="mt-3"><Input ref={input} label="Attach files" type="file" multiple accept={ACCEPT} disabled={busy} hint="PDF, JPG, PNG, WebP, Excel, Word, CSV or text. Up to 10 MB each." wrap="max-w-md" onChange={(e) => void send([...(e.target.files ?? [])])} />{busy && <p role="status" className="mt-2 text-soft">Attaching…</p>}{failed.map((x) => <Alert key={x} tone="bad">{x}</Alert>)}</div>;
}
export const RemoveFile = ({ company, id, name }: { company: string; id: string; name: string }) => <Reveal label="Remove" danger>{(close) => <ActionForm action={removeAttachment} hidden={{ company, file: id }}>{(busy) => <><Input label={`Reason for removing ${name}`} name="reason" maxLength={200} required /><Foot busy={busy} label="Remove file" danger close={close} /></>}</ActionForm>}</Reveal>;
