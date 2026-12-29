import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Attachments } from "@/components/attachments";
import { PrintButton } from "@/components/print-button";
import { Pager, State } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Alert, Bar, Empty, H2, num, Table } from "@/components/ui/misc";
import { ApproveReturn, DeleteReturn, PrepareReturn, RecordFiling, ReopenReturn } from "@/components/vat-forms";
import { requireCompany } from "@/lib/auth";
import { ukDate, ukTime } from "@/lib/format";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence, money } from "@/lib/money";
import { loadFigures } from "@/lib/reports";
import { VAT_BOXES, VAT_RETURN_COLUMNS, vatEntryRow, vatReturnRow } from "@/lib/schemas";
import { skipOf } from "@/lib/trade";

export const metadata: Metadata = { title: "VAT return" };
const SIZE = 50, SHOW: [string, string][] = [["", "All"], ["1", "Box 1"], ["4", "Box 4"], ["6", "Box 6"], ["7", "Box 7"], ["0", "In no box"]];
export default async function VatReturn({ params, searchParams }: { params: Promise<{ company: string; ret: string }>; searchParams: Query }) {
  const p = await params, { company: c, role, user, db } = await requireCompany(p.company, `vat/returns/${p.ret}`), q = await searchParams; if (!z.uuid().safeParse(p.ret).success) notFound();
  const got = await db.from("vat_returns").select(VAT_RETURN_COLUMNS).eq("company_id", c.id).eq("id", p.ret).maybeSingle(); if (got.error) throw new Error("The VAT return could not be loaded."); if (!got.data) notFound();
  const r = vatReturnRow.parse(got.data), box = SHOW.some(([v]) => v && v === one(q.box)) ? one(q.box) : "", skip = skipOf(q.skip), here = `/c/${c.id}/vat/returns/${r.id}`, books = role === "owner" || role === "accountant", at = { company: c.id, id: r.id, version: r.version };
  const [f, entries, people] = await Promise.all([loadFigures(db, c.id, r.id), report(db, "vat_return_entries", { p_company: c.id, p_return: r.id, p_box: box ? Number(box) : null, p_offset: skip, p_limit: SIZE }, vatEntryRow), db.from("profiles").select("id,full_name,email").in("id", [r.prepared_by, r.approved_by].filter((x) => x !== null))]);
  const names = new Map(z.array(z.object({ id: z.uuid(), full_name: z.string().nullable(), email: z.string() })).parse(people.data ?? []).map((x) => [x.id, x.full_name || x.email])), kept = [r.box1, r.box2, r.box3, r.box4, r.box5, r.box6, r.box7, r.box8, r.box9], boxes = r.status === "open" ? f.boxes : kept.map((x) => x ?? 0), pay = boxes[2]! >= boxes[3]!, blocks = f.notes.filter((n) => n.level === "block"), checks = f.notes.filter((n) => n.level === "check"), mine = r.prepared_by === user.id && c.separate_approver, total = entries[0]?.total_rows ?? 0;
  return <><Bar title={<>VAT return <State state={r.status} /></>}><span className="flex gap-2.5 print:hidden"><Button asChild variant="outline"><a href={`/c/${c.id}/download/vat-return?${new URLSearchParams({ return: r.id })}`} download>Download CSV</a></Button><PrintButton /></span></Bar>
    <p className="mb-3">{c.name}{c.vat_number && `, VAT number ${c.vat_number}`}. {ukDate(r.start_date)} to {ukDate(r.end_date)}.</p>
    {blocks.map((n) => <Alert key={n.code + n.message} tone="bad">{n.message}</Alert>)}{r.status === "prepared" && !f.unchanged && <Alert tone="bad">Entries have changed since this return was prepared. Reopen it and prepare it again.</Alert>}{r.status === "approved" && !f.unchanged && <Alert tone="bad">The entries no longer match this approved return. Stop posting and report this.</Alert>}{checks.length > 0 && <Alert><p className="font-medium">Check before approving</p><ul className="list-disc pl-5">{checks.map((n) => <li key={n.code}>{n.message}</li>)}</ul></Alert>}
    <Table head={["Box", "", ">£"]}>{VAT_BOXES.map((name, i) => <tr key={name} className={i === 4 ? "bg-head font-semibold" : undefined}><td>{i + 1}</td><td>{i === 4 ? (pay ? "Net VAT to pay HMRC" : "Net VAT to reclaim from HMRC") : name}</td><td className={num} data-testid={`box${i + 1}`}>{i > 4 ? formatPence(boxes[i]!).slice(0, -3) : formatPence(boxes[i]!)}</td></tr>)}</Table>
    {f.corrected !== 0 && <p className="mt-2 text-soft">Corrections of earlier returns: {money(Math.abs(f.corrected))} {f.corrected > 0 ? "owed to HMRC" : "owed to you"}. The limit on this return is {money(f.error_limit)}.</p>}
    <div className="mt-4 print:hidden">{r.prepared_at && <p className="mb-1 text-soft">Prepared by {names.get(r.prepared_by!) ?? "a former user"}, {ukTime(r.prepared_at)}.</p>}{r.approved_at && <p className="mb-1 text-soft">Approved by {names.get(r.approved_by!) ?? "a former user"}, {ukTime(r.approved_at)}.</p>}{r.filed_on && <p className="mb-1 text-soft">Filed on {ukDate(r.filed_on)}. HMRC reference {r.filing_reference}.</p>}
      {books && <div className="mt-3 flex flex-wrap items-start gap-2.5">{r.status === "open" && <>{!blocks.length && <PrepareReturn {...at} />}<DeleteReturn {...at} /></>}{r.status === "prepared" && <>{mine ? <p className="py-2 text-soft">A different person must approve this, because you prepared it.</p> : f.unchanged && !blocks.length && <ApproveReturn {...at} />}<ReopenReturn {...at} /></>}</div>}
      {books && r.status === "approved" && !r.filed_on && <><H2>Record the filing</H2><RecordFiling {...at} /></>}</div>
    <div className="print:hidden"><H2>Entries</H2><nav aria-label="Box" className="mb-3 flex flex-wrap gap-2">{SHOW.map(([v, t]) => <Button key={v} asChild variant={v === box ? "default" : "outline"}><Link href={v ? `${here}?box=${v}` : here} aria-current={v === box ? "page" : undefined}>{t}</Link></Button>)}</nav>
      {entries.length ? <Table head={["Tax point", "Entry", "Name", "VAT", "Boxes", ">Value", ">VAT"]}>{entries.map((e, i) => <tr key={i}><td>{ukDate(e.tax_point)}</td><td>{e.journal_id ? <Link className="text-brand underline" href={`/c/${c.id}/journals/${e.journal_id}`}>{e.description}</Link> : e.description}</td><td>{e.contact}</td><td>{e.vat_name}</td><td className="whitespace-nowrap">{[e.vat ? e.vat_box : null, e.value_box].filter(Boolean).join(", ") || "None"}</td><td className={num}>{e.net ? formatPence(e.net) : ""}</td><td className={num}>{e.vat ? formatPence(e.vat) : ""}</td></tr>)}</Table> : <Empty>No entries.</Empty>}<Pager skip={skip} size={SIZE} more={skip + SIZE < total} params={box ? { box } : {}} /></div><Attachments db={db} company={c.id} kind="vat_return" record={r.id} role={role} user={user.id} /></>;
}
