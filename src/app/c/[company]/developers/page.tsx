import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { CreateKey, KeyControls, TestCompany } from "@/components/api-forms";
import { Alert, Empty, H1, H2, num, Table, Tag } from "@/components/ui/misc";
import { ENDPOINTS } from "@/lib/api/spec";
import { requireCompany } from "@/lib/auth";
import { ukDate, ukTime } from "@/lib/format";

export const metadata: Metadata = { title: "API and developers" };
const keyRow = z.object({ id: z.uuid(), name: z.string(), hint: z.string(), permissions: z.array(z.string()), created_by_name: z.string(), created_at: z.string(), expires_at: z.string(), last_used_at: z.string().nullable(), state: z.enum(["working", "replaced", "expired", "stopped", "maker_left"]) });
const askRow = z.object({ id: z.number(), at: z.string(), key_name: z.string(), op: z.string(), status: z.number(), code: z.string().nullable(), record_id: z.string().nullable(), ms: z.number(), ref: z.string().nullable() });
const licence = z.object({ starts_on: z.string(), ends_on: z.string(), per_minute: z.number(), per_day: z.number() });
const STATE = { working: ["Working", "good"], replaced: ["Replaced, stops within a day", "pick"], expired: ["Expired", "info"], stopped: ["Stopped", "info"], maker_left: ["Its maker has left", "bad"] } as const, MAY: Record<string, string> = { read: "Read", write_contacts: "add contacts", write_invoices: "add draft invoices", write_bills: "add draft bills" };
const TITLES = new Map(ENDPOINTS.map((e) => [e.op, e.title])), today = () => new Date().toLocaleDateString("en-CA", { timeZone: "Europe/London" });

export default async function Developers({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Promise<{ failed?: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "developers"), failed = (await searchParams).failed === "1", test = c.environment === "test";
  if (role !== "owner") return <><H1>API and developers</H1><p className="text-soft">Only an owner can make keys for other software. The <Link className="text-brand underline" href="/developers">developer guide</Link> is open to everyone.</p></>;
  const [k, r, l, o] = await Promise.all([db.schema("api").rpc("list_api_keys", { p_company: c.id }), db.schema("api").rpc("list_api_requests", { p_company: c.id, p_failed: failed, p_limit: 25 }), db.from("api_licences").select("starts_on,ends_on,per_minute,per_day").eq("company_id", c.id).maybeSingle(), db.from("companies").select("id,name").eq("environment", "test").eq("organisation_id", c.organisation_id)]);
  if (k.error || r.error || l.error || o.error) throw new Error("The keys could not be loaded.");
  const keys = z.array(keyRow).parse(k.data), asked = z.array(askRow).parse(r.data), lic = l.data ? licence.parse(l.data) : null, active = !!lic && lic.ends_on >= today(), tests = z.array(z.object({ id: z.uuid(), name: z.string() })).parse(o.data), live = keys.filter((x) => ["working", "replaced", "maker_left"].includes(x.state)), old = keys.filter((x) => !live.includes(x));
  const row = (x: (typeof keys)[number], open: boolean) => <tr key={x.id}><td><strong className="font-medium">{x.name}</strong><br /><code className="text-[13px] text-soft">{x.hint}</code></td><td>{x.permissions.map((p) => MAY[p] ?? p).join(", ")}<br /><span className="text-sm text-soft">Made by {x.created_by_name}</span></td><td>{x.last_used_at ? ukTime(x.last_used_at) : "Never"}</td><td><Tag tone={STATE[x.state][1]}>{STATE[x.state][0]}</Tag><br /><span className="text-sm text-soft">{x.state === "stopped" ? "" : `${x.state === "expired" ? "On" : "Until"} ${ukDate(x.expires_at.slice(0, 10))}`}</span></td>{open && <td><KeyControls company={c.id} id={x.id} name={x.name} test={test} canReplace={x.state === "working"} /></td>}</tr>;
  return <><H1>API and developers</H1><p className="max-w-2xl text-soft">Let other software read these books and add drafts, for example from Power Automate or n8n. A person still approves everything. <Link className="text-brand underline" href="/developers">Read the guide</Link> or <Link className="text-brand underline" href="/developers/playground">try the playground</Link>.</p>
    <H2>{test ? "Test environment" : "Live environment"}</H2>
    {test ? <Alert>This is a test company. Its keys are free, and everything in it is invented. Limits: 60 requests a minute and 1,000 a day.</Alert>
      : active ? <Alert tone="good">API licence active until {ukDate(lic.ends_on)}. Limits: {lic.per_minute} requests a minute and {lic.per_day.toLocaleString("en-GB")} a day.</Alert>
      : <Alert>{lic ? `The API licence ended on ${ukDate(lic.ends_on)}.` : "This company has no API licence."} Live keys need one. <Link className="text-brand underline" href="/contact">Ask us for a licence</Link>. You can build and test without it.</Alert>}
    {!test && <div className="my-4 flex flex-wrap items-center gap-x-5 gap-y-3">{tests.length < 3 && <TestCompany company={c.id} />}{tests.map((t) => <Link key={t.id} className="text-brand underline" href={`/c/${t.id}/developers`}>Open {t.name}</Link>)}</div>}
    <H2>Keys</H2>{live.length ? <Table head={["Key", "May do", "Last used", "State", ""]}>{live.map((x) => row(x, true))}</Table> : <Empty>No working keys.</Empty>}
    {old.length > 0 && <details className="mt-4"><summary className="py-2 text-soft">Keys that no longer work ({old.length})</summary><Table head={["Key", "Could do", "Last used", "State"]}>{old.map((x) => row(x, false))}</Table></details>}
    {(test || active) && <><H2>Make a key</H2><CreateKey company={c.id} test={test} /></>}
    <H2>Requests</H2><p className="mb-3 flex flex-wrap gap-4 text-soft">The last 25{failed ? " that were refused" : ""}. The log keeps no names, amounts or keys, and lasts 90 days. <Link className="text-brand underline" href={failed ? "?" : "?failed=1"} scroll={false}>{failed ? "Show all" : "Show refused only"}</Link></p>
    {asked.length ? <Table head={["When", "Key", "Request", "Answer", ">Time", "Reference"]}>{asked.map((x) => <tr key={x.id}><td className="whitespace-nowrap">{ukTime(x.at)}</td><td>{x.key_name}</td><td>{TITLES.get(x.op) ?? "Unknown"}{x.record_id && /^(invoices|bills)\./.test(x.op) && x.status < 300 && <> <Link className="text-brand underline" href={`/c/${c.id}/${x.op.split(".")[0]}/${x.record_id}`}>open</Link></>}</td><td><Tag tone={x.status < 300 ? "good" : "bad"}>{x.status}</Tag> {x.status >= 400 && <code className="text-[13px]">{x.code}</code>}</td><td className={num}>{x.ms} ms</td><td><code className="text-[13px] text-soft">{x.ref}</code></td></tr>)}</Table> : <Empty>{failed ? "Nothing was refused." : "Nothing yet. The first request will show here."}</Empty>}</>;
}
