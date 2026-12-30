"use client";
import Link from "next/link";
import { useRef, useState } from "react";
import { createApiKey, createTestCompany, replaceApiKey, stopApiKey } from "@/app/api-actions";
import { ActionForm } from "@/components/action-form";
import { Copy } from "@/components/copy";
import { Button } from "@/components/ui/button";
import { Checkbox, Input, Select } from "@/components/ui/field";
import { Alert } from "@/components/ui/misc";
import { PERMISSIONS } from "@/lib/api/spec";

/** The only time the whole key is on a screen. */
const NewKey = ({ token, test, close }: { token: string; test: boolean; close: () => void }) => <Alert tone="info"><p className="font-semibold">Copy this key now. It won&apos;t be shown again.</p><p className="my-2 break-all rounded border border-line bg-bg p-3 font-mono text-[13.5px]" data-testid="api-key">{token}</p>
  <p className="mb-3 text-soft">Keep it in the secret or credential store of the tool that uses it. Never put it in a web page, a shared document, a chat or an email. {test ? "It opens invented data only." : "It opens your real books."}</p><span className="flex flex-wrap gap-2.5"><Copy text={token}>Copy key</Copy>{test && <Button asChild variant="outline"><Link href="/developers/playground">Open the playground</Link></Button>}<Button variant="outline" type="button" onClick={close}>I have saved it</Button></span></Alert>;

export function CreateKey({ company, test }: { company: string; test: boolean }) {
  const [token, setToken] = useState(""), form = useRef<HTMLDivElement>(null);
  if (token) return <NewKey token={token} test={test} close={() => setToken("")} />;
  return <div ref={form}><ActionForm action={createApiKey} hidden={{ company }} className="grid max-w-2xl gap-4" onDone={(r) => setToken(r.data?.token ?? "")}>{(busy) => <><div className="grid gap-4 sm:grid-cols-[2fr_1fr]"><Input label="Name" name="name" maxLength={60} required hint="What will use it, such as Power Automate bills." /><Select label="Works for" name="days" defaultValue="90" options={[["30", "30 days"], ["90", "90 days"], ["180", "6 months"], ["365", "1 year"]]} /></div>
    <fieldset><legend className="font-medium">What may it do?</legend><p className="mb-1 text-sm text-soft">Choose only what the tool needs. A key can never approve, pay, delete or change who has access.</p>{Object.entries(PERMISSIONS).map(([k, t]) => <Checkbox key={k} label={t} name="permissions" value={k} defaultChecked={k === "read"} />)}</fieldset><Button disabled={busy} className="justify-self-start">{busy ? "Making…" : `Make a ${test ? "test" : "live"} key`}</Button></>}</ActionForm></div>;
}
export function KeyControls({ company, id, name, test, canReplace }: { company: string; id: string; name: string; test: boolean; canReplace: boolean }) {
  const [ask, setAsk] = useState<"" | "stop" | "replace">(""), [token, setToken] = useState("");
  if (token) return <NewKey token={token} test={test} close={() => { setToken(""); setAsk(""); }} />;
  if (ask === "stop") return <ActionForm action={stopApiKey} hidden={{ company, id }}>{(busy) => <span className="grid gap-2">Anything that uses {name} stops working at once.<span className="flex gap-2"><Button variant="danger" disabled={busy}>Stop key</Button><Button type="button" variant="outline" onClick={() => setAsk("")}>Keep it</Button></span></span>}</ActionForm>;
  if (ask === "replace") return <ActionForm action={replaceApiKey} hidden={{ company, id }} onDone={(r) => setToken(r.data?.token ?? "")}>{(busy) => <span className="grid gap-2">You get a new key with the same settings. The old one works for 24 more hours.<span className="flex gap-2"><Button disabled={busy}>Replace key</Button><Button type="button" variant="outline" onClick={() => setAsk("")}>Cancel</Button></span></span>}</ActionForm>;
  return <span className="flex gap-4">{canReplace && <Button variant="link" type="button" onClick={() => setAsk("replace")}>Replace<span className="sr-only"> {name}</span></Button>}<Button variant="link" type="button" onClick={() => setAsk("stop")}>Stop<span className="sr-only"> {name}</span></Button></span>;
}
export const TestCompany = ({ company }: { company: string }) => <ActionForm action={createTestCompany} hidden={{ company }}>{(busy) => <Button disabled={busy} variant="next">{busy ? "Making…" : "Make a test company"}</Button>}</ActionForm>;
