"use client";
import { useRef, useState } from "react";
import { Copy } from "@/components/copy";
import { Button } from "@/components/ui/button";
import { Alert, Tag } from "@/components/ui/misc";
import { cn } from "@/lib/cn";
import { ENDPOINTS, type Endpoint } from "@/lib/api/spec";

const pretty = (v: unknown) => JSON.stringify(v, null, 2), slots = (e: Endpoint) => [...(e.path.includes("{id}") ? [{ name: "id", words: "The id of the record.", choices: undefined }] : []), ...(e.query ?? [])];
const HOW = ["cURL", "JavaScript", "Python", "Power Automate"] as const;
type Answer = { status: number; text: string; ms: number; left: string | null; ref: string | null };
async function ask(path: string, key: string, e: Endpoint, idem: string, body: string): Promise<Answer | null> {
  const t = performance.now();
  try {
    const r = await fetch(path, { method: e.method, credentials: "omit", headers: { "X-API-Key": key, ...(e.body ? { "Idempotency-Key": idem, "Content-Type": "application/json" } : {}) }, ...(e.body ? { body } : {}) }), raw = await r.text(); let text = raw; try { text = pretty(JSON.parse(raw)); } catch { /* Not JSON. Show it as it came. */ }
    return { status: r.status, text, ms: Math.round(performance.now() - t), left: r.headers.get("x-ratelimit-remaining"), ref: r.headers.get("x-request-id") };
  } catch { return null; }
}
/** Every sample hides the key: people paste samples into chats and tickets. */
function sample(how: (typeof HOW)[number], e: Endpoint, url: string, body: string, idem: string) {
  const post = !!e.body;
  if (how === "cURL") return [`curl "${url}" \\`, `  -H "X-API-Key: $LEDGER_KEY"${post ? " \\" : ""}`, ...(post ? [`  -H "Idempotency-Key: ${idem}" \\`, `  -H "Content-Type: application/json" \\`, `  -d '${body.replace(/'/g, "'\\''")}'`] : [])].join("\n");
  if (how === "JavaScript") return `// Run this on a server, never in a web page.\nconst r = await fetch("${url}", {\n${post ? '  method: "POST",\n' : ""}  headers: {\n    "X-API-Key": process.env.LEDGER_KEY,${post ? `\n    "Idempotency-Key": "${idem}",\n    "Content-Type": "application/json",` : ""}\n  },${post ? `\n  body: JSON.stringify(${body.replace(/\n/g, "\n  ")}),` : ""}\n});\nconst answer = await r.json();\nif (!r.ok) throw new Error(answer.error.message);`;
  if (how === "Python") return `import json, os, requests\n\nr = requests.${post ? "post" : "get"}(\n    "${url}",\n    headers={"X-API-Key": os.environ["LEDGER_KEY"]${post ? `, "Idempotency-Key": "${idem}"` : ""}},${post ? `\n    json=json.loads(r"""${body}"""),` : ""}\n    timeout=30,\n)\nr.raise_for_status()\nprint(r.json())`;
  return `Action: HTTP\n\nMethod: ${e.method}\nURI: ${url}\n\nHeaders\n  X-API-Key: your key, from Azure Key Vault or a secure input${post ? `\n  Idempotency-Key: the message id of the email, or another value that stays the same on a retry\n  Content-Type: application/json\n\nBody\n${body}` : ""}\n\nThen, under Settings, turn on Secure inputs so the key stays out of the run history.`;
}
export function Playground({ site }: { site: string }) {
  const [op, setOp] = useState("company.get"), e = ENDPOINTS.find((x) => x.op === op)!, [key, setKey] = useState(""), [vals, setVals] = useState<Record<string, string>>({}), [body, setBody] = useState(""), [idem, setIdem] = useState("example-0001"), [how, setHow] = useState<(typeof HOW)[number]>("cURL"), [got, setGot] = useState<Answer | null>(null), [bad, setBad] = useState(""), [busy, setBusy] = useState(false), out = useRef<HTMLElement>(null);
  const choose = (x: Endpoint) => { setOp(x.op); setGot(null); setBad(""); setVals({}); setBody(x.send ? pretty(x.send) : ""); setIdem(`playground-${crypto.randomUUID().slice(0, 8)}`); };
  const q = new URLSearchParams(Object.entries(vals).filter(([k, v]) => k !== "id" && v.trim()).map(([k, v]) => [k, v.trim()])).toString(), path = `/api/v1${e.path.replace("{id}", encodeURIComponent(vals.id?.trim() || "{id}"))}${q ? `?${q}` : ""}`;
  async function send() {
    const k = key.trim(); setBad(""); if (k.startsWith("lk_live_")) return setBad("That is a live key. The playground accepts test keys only, so you can't change real books by mistake. If other people can see your screen, replace it."); if (!k.startsWith("lk_test_")) return setBad("Paste a test key first. It starts with lk_test_."); if (e.path.includes("{id}") && !vals.id?.trim()) return setBad("Paste an id. A list request shows them.");
    setBusy(true); const r = await ask(path, k, e, idem, body); setBusy(false); if (!r) return setBad("The connection dropped. Send it again with the same Idempotency-Key. Nothing is added twice."); setGot(r); requestAnimationFrame(() => out.current?.scrollIntoView({ block: "nearest" }));
  }
  const field = "field min-h-[38px] w-full rounded-[5px] border border-line bg-bg px-2.5 max-sm:min-h-11", code = "overflow-x-auto rounded-md p-4 font-mono text-[13px] leading-relaxed";
  return <div className="mx-auto max-w-6xl px-5">
    <div className="grid items-end gap-4 rounded-md border border-line bg-head p-4 sm:grid-cols-[1fr_auto]"><label className="grid gap-1 font-medium">Your test key<input type="password" autoComplete="off" spellCheck={false} value={key} onChange={(x) => setKey(x.target.value)} placeholder="lk_test_…" className={cn(field, "font-mono font-normal")} aria-describedby="key-help" /></label><span className="justify-self-start"><Tag tone="good">Test data only</Tag></span><p id="key-help" className="text-sm text-soft sm:col-span-2">Make one in your test company, under API and developers. This page forgets it when you leave. Without a key you can still read every example.</p></div>
    <div className="mt-8 grid grid-cols-[minmax(0,1fr)] gap-8 lg:grid-cols-[250px_minmax(0,1fr)]">
      <nav aria-label="Requests" className="max-lg:hidden"><ul className="grid gap-0.5">{ENDPOINTS.map((x) => <li key={x.op}><button type="button" aria-current={x.op === op} onClick={() => choose(x)} className={cn("press flex w-full cursor-pointer items-baseline gap-2.5 rounded-[5px] px-2.5 py-1.5 text-left hover:bg-head", x.op === op && "bg-pick font-semibold text-brand")}><span className={cn("w-9 flex-none font-mono text-[12px]", x.method === "GET" ? "text-soft" : "text-brand")}>{x.method}</span>{x.title}</button></li>)}</ul></nav>
      <div className="min-w-0"><label className="mb-6 grid gap-1 font-medium lg:hidden">Request<select className={cn(field, "font-normal")} value={op} onChange={(x) => choose(ENDPOINTS.find((y) => y.op === x.target.value)!)}>{ENDPOINTS.map((x) => <option key={x.op} value={x.op}>{x.title}</option>)}</select></label>
        <h2 className="text-2xl font-bold">{e.title}</h2><p className="mt-1 max-w-2xl text-soft">{e.words}</p><p className="mt-4 break-all rounded-md border border-line px-3 py-2.5 font-mono text-[13.5px]"><strong>{e.method}</strong> {path}</p>
        <form className="mt-5 grid gap-4" onSubmit={(x) => { x.preventDefault(); void send(); }}>
          {slots(e).length > 0 && <div className="grid gap-4 sm:grid-cols-2">{slots(e).map((f) => <label key={`${op}${f.name}`} className="grid content-start gap-1"><span className="font-mono text-[13.5px]">{f.name}</span>{f.choices ? <select className={field} value={vals[f.name] ?? ""} onChange={(x) => setVals({ ...vals, [f.name]: x.target.value })}><option value="">Any</option>{f.choices.map((c) => <option key={c}>{c}</option>)}</select> : <input className={field} value={vals[f.name] ?? ""} onChange={(x) => setVals({ ...vals, [f.name]: x.target.value })} />}<span className="text-sm text-soft">{f.words}</span></label>)}</div>}
          {e.body && <><label className="grid gap-1"><span className="font-mono text-[13.5px]">Idempotency-Key</span><input className={cn(field, "font-mono text-[13.5px]")} value={idem} onChange={(x) => setIdem(x.target.value)} /><span className="text-sm text-soft">Send twice with the same value, and only one is added.</span></label><label className="grid gap-1"><span className="font-medium">Body</span><textarea spellCheck={false} rows={Math.min(18, body.split("\n").length + 1)} className={cn(field, "py-2.5 font-mono text-[13px] leading-relaxed")} value={body} onChange={(x) => setBody(x.target.value)} />{e.body.some((f) => f.name === "contact_id") && <span className="text-sm text-soft">Change contact_id to one of yours. List customers and suppliers shows them.</span>}</label></>}
          <Button disabled={busy} variant="next" className="justify-self-start">{busy ? "Sending…" : "Send request"}</Button></form>
        {bad && <Alert tone="bad">{bad}</Alert>}
        <section ref={out} aria-live="polite" className="mt-7 scroll-mt-24"><div className="mb-2 flex flex-wrap items-center gap-3"><h3 className="text-lg font-semibold">{got ? "Answer" : "Example answer"}</h3>{got ? <><Tag tone={got.status < 400 ? "good" : "bad"}>{got.status}</Tag><span className="text-sm text-soft">{got.ms} ms{got.left !== null && `, ${got.left} requests left this minute`}{got.ref && `, reference ${got.ref}`}</span></> : <Tag>{e.body ? 201 : 200}</Tag>}</div><pre tabIndex={0} aria-label="Answer" className={cn(code, "on-dark max-h-[440px] bg-aubergine text-lilac", got && "opens")} key={got?.ref ?? op}>{got ? got.text : pretty(e.answer)}</pre></section>
        <section className="mt-8"><h3 className="mb-2 text-lg font-semibold">The same request from your own tool</h3><div role="group" aria-label="Tool" className="mb-3 flex flex-wrap gap-2">{HOW.map((h) => <button key={h} type="button" aria-pressed={h === how} onClick={() => setHow(h)} className={cn("press cursor-pointer rounded-[5px] border px-3 py-1.5 max-sm:min-h-11", h === how ? "border-brand bg-pick font-medium text-brand" : "border-line hover:border-brand")}>{h}</button>)}</div><pre tabIndex={0} aria-label="Sample" className={cn(code, "border border-line bg-head")}>{sample(how, e, site + path, body, idem)}</pre><p className="mt-3"><Copy text={sample(how, e, site + path, body, idem)}>Copy</Copy></p></section>
      </div></div></div>;
}
