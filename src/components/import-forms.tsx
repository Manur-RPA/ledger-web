"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { bringInFile, type Brought, type Kind } from "@/app/import-actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert, H2, num, Table, Tag } from "@/components/ui/misc";
import { useEarlyFile } from "@/components/use-early-file";
import { formatPence, money } from "@/lib/money";

const some = (n: number, many: string) => `${n} ${n === 1 ? many.replace(/s$/, "") : many}`;
const WORDS: Record<Kind, { many: string; blank: string; press: (n: number) => string; detail: string; exists: string }> = {
  customers: { many: "customers", blank: "customers", press: (n) => `Import ${some(n, "customers")}`, detail: "Email", exists: "Already here" }, suppliers: { many: "suppliers", blank: "suppliers", press: (n) => `Import ${some(n, "suppliers")}`, detail: "Email", exists: "Already here" },
  invoices: { many: "unpaid invoices", blank: "unpaid-invoices", press: (n) => `Post ${some(n, "unpaid invoices")}`, detail: "Number", exists: "Already here" }, bills: { many: "unpaid bills", blank: "unpaid-bills", press: (n) => `Post ${some(n, "unpaid bills")}`, detail: "Number", exists: "Already here" }, balances: { many: "balances", blank: "trial-balance", press: (n) => `Make a draft with ${some(n, "balances")}`, detail: "Goes to", exists: "Left out" },
};
export function BringInForm({ company, kind, date = "" }: { company: string; kind: Kind; date?: string }) {
  const w = WORDS[kind], router = useRouter(), [text, setText] = useState(""), [name, setName] = useState(""), [day, setDay] = useState(date), [seen, setSeen] = useState<Extract<Brought, { ok: true }> | null>(null), [error, setError] = useState(""), [done, setDone] = useState(""), [busy, setBusy] = useState(false), key = useRef("");
  const ask = async (t: string, d: string, save: boolean) => {
    setBusy(true); setError("");
    try {
      if (!save || !key.current) key.current = crypto.randomUUID(); const x = await bringInFile(company, kind, t, d, save, key.current);
      if (!x.ok) { setError(x.error); if (!save) setSeen(null); } else if (!save) setSeen(x); else if (x.result.draft_id) router.push(`/c/${company}/journals/drafts/${x.result.draft_id}`); else { setDone(`Added ${some(x.result.added, w.many)}.`); setSeen(null); router.refresh(); }
    } catch { setError("The connection dropped. Try again. It is safe to press the button twice."); } finally { setBusy(false); }
  };
  const take = async (f?: File) => { setDone(""); setSeen(null); setError(""); if (!f) return; if (f.size > 2_000_000) return setError("The file is larger than 2 MB."); const t = await f.text(); setText(t); setName(f.name); await ask(t, day, false); }, early = useEarlyFile((f) => void take(f[0]));
  const rows = seen?.result.rows ?? [], count = (k: string) => rows.filter((x) => x.result === k).length, good = count("new") + count("joined"), amounts = rows.some((x) => x.amount !== undefined), r = seen?.result, gap = (r?.debit ?? 0) - (r?.credit ?? 0);
  const label = { new: [kind === "balances" ? "In the draft" : "Will be added", "good"], joined: ["Will be both", "pick"], exists: [w.exists, "info"], problem: ["Left out", "bad"] } as const;
  return <div className="card p-5">
    <div className="grid max-w-2xl items-start gap-4 sm:grid-cols-2">{kind === "balances" && <Input label="Balances on" type="date" value={day} hint="The last day before you start here." onChange={(e) => { setDay(e.target.value); if (text && seen) void ask(text, e.target.value, false); }} />}<Input label={kind === "balances" ? "Trial balance (CSV)" : `File of ${w.many} (CSV)`} type="file" accept=".csv,text/csv" disabled={busy} ref={early} onChange={(e) => void take(e.target.files?.[0])} hint="Export it from your old software as CSV." /></div><p className="mt-2 text-sm text-soft">Or fill in <a className="text-brand underline" href={`/templates/${w.blank}.csv`} download>an example file</a>.</p>
    {busy && <p role="status" className="mt-3 text-soft">Working…</p>}{error && <Alert tone="bad">{error}</Alert>}{done && <Alert tone="good">{done}</Alert>}
    {seen && r && <><H2>{name}</H2><p className="mb-3">{kind === "balances" ? `Found: ${good}. Not found: ${count("problem")}. Debits ${money(r.debit ?? 0)}, credits ${money(r.credit ?? 0)}.` : `Will be added: ${good}${r.total !== undefined ? `, ${money(r.total)} in all` : ""}. Already here: ${count("exists")}. Left out because something is wrong: ${count("problem")}.`}{seen.skipped.length > 0 && ` Payments and journals are left out: ${seen.skipped.slice(0, 5).join(", ")}${seen.skipped.length > 5 ? ` and ${seen.skipped.length - 5} more` : ""}. Enter these by hand.`}</p>
      {kind === "balances" && gap !== 0 && <Alert tone="bad">The file doesn&apos;t balance. It is out by {money(Math.abs(gap))}. Check that you exported every account.</Alert>}{kind === "balances" && gap === 0 && count("problem") > 0 && <Alert>Import your <Link className="text-brand underline" href={`/c/${company}/accounts/import`}>chart of accounts</Link> first to find more, or add the missing ones in the draft.</Alert>}
      {good > 0 && <Button type="button" className="mb-4" disabled={busy} onClick={() => ask(text, day, true)}>{w.press(good)}</Button>}
      <Table head={["Row", "Name", w.detail, ...(amounts ? [">Amount"] : []), "What happens", "Note"]}>{rows.map((x) => <tr key={x.row}><td>{x.row}</td><td>{x.name}</td><td className="break-all">{x.detail}</td>{amounts && <td className={num}>{x.amount !== undefined && formatPence(x.amount)}</td>}<td><Tag tone={label[x.result][1]}>{label[x.result][0]}</Tag></td><td>{x.note}</td></tr>)}</Table></>}</div>;
}
