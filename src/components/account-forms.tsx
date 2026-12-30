"use client";
import Link from "next/link";
import { useState } from "react";
import { makeRecoveryCodes, useRecoveryCode as redeem } from "@/app/account-actions";
import { ActionForm } from "@/components/action-form";
import { Copy } from "@/components/copy";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert } from "@/components/ui/misc";

/** The only time the codes are on a screen. */
export function RecoveryCodes({ left, next, app }: { left: number; next?: string; app: string }) {
  const [codes, setCodes] = useState<string[]>([]);
  if (codes.length) { const text = `${app} recovery codes\nEach code works once. Keep them away from your phone.\n\n${codes.join("\n")}\n`; return <Alert><p className="font-semibold">Save these codes now. They won&apos;t be shown again.</p><ol data-testid="codes" className="my-3 grid max-w-md grid-cols-1 gap-x-6 gap-y-1 rounded border border-line bg-bg p-3 font-mono text-[14px] sm:grid-cols-2">{codes.map((c) => <li key={c}>{c}</li>)}</ol><p className="mb-3 text-soft">Print them, or keep them in a password manager. Don&apos;t keep them only on the phone that you use to sign in.</p><span className="flex flex-wrap gap-2.5"><Button asChild variant="outline"><a href={`data:text/plain;charset=utf-8,${encodeURIComponent(text)}`} download="recovery-codes.txt">Download</a></Button><Copy text={text}>Copy</Copy>{next ? <Button asChild variant="next"><Link href={next}>I have saved them</Link></Button> : <Button type="button" variant="next" onClick={() => setCodes([])}>I have saved them</Button>}</span></Alert>; }
  return <>{left > 0 ? <p className="mb-3">You have {left} codes that work.</p> : <Alert>You have no recovery codes.</Alert>}<ActionForm action={makeRecoveryCodes} onDone={(r) => setCodes(r.data?.codes?.split(" ") ?? [])}>{(busy) => <span className="flex flex-wrap items-center gap-4"><Button disabled={busy} variant={left ? "outline" : "next"}>{busy ? "Making…" : left ? "Make new codes" : "Make recovery codes"}</Button>{next && <Link className="text-brand underline" href={next}>Do this later</Link>}{left > 0 && <span className="text-soft">Your old codes will stop working.</span>}</span>}</ActionForm></>;
}
export const LostPhone = () => <details className="mt-6 border-t border-line pt-4"><summary className="text-brand">Lost your phone?</summary><ActionForm action={redeem} className="grid gap-3 pt-3">{(busy) => <><p className="text-soft">Use one of the recovery codes that you saved. Your old phone and your other devices are signed out, and then you set up a new phone.</p><Input label="Recovery code" name="code" autoComplete="off" autoCapitalize="none" spellCheck={false} maxLength={40} required /><Button variant="next" disabled={busy} className="w-full">{busy ? "Please wait…" : "Use recovery code"}</Button><p className="text-sm text-soft">No codes? <Link className="text-brand underline" href="/contact">Contact us</Link>. We must check who you are first.</p></>}</ActionForm></details>;
