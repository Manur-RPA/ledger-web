import { z } from "zod";
import { requireCompany } from "@/lib/auth";
import { pounds, writeCsv } from "@/lib/csv";
import { ukDate } from "@/lib/format";
import { range, report } from "@/lib/ledger";
import { chosen, loadBalance, loadFigures, loadProfit } from "@/lib/reports";
import { exportRow, SOURCES, statementRow, unusedRow, VAT_BOXES, vatEntryRow, vatReturnRow, type Section } from "@/lib/schemas";

type Rows = Parameters<typeof writeCsv>[0];
/** Reports as CSV files. Each uses the same database report as its page, so the numbers and the permissions are the same. */
export async function GET(req: Request, { params }: { params: Promise<{ company: string; what: string }> }) {
  const p = await params, { company: c, role, db } = await requireCompany(p.company, ""), q = Object.fromEntries(new URL(req.url).searchParams), d = range(c, q), id = (v: unknown) => z.uuid().safeParse(v).success, block = (title: string, s: Section, two: boolean): Rows => s.rows.map((r) => [title, r.code, r.name, pounds(r.amount), ...(two ? [pounds(r.compare)] : [])]); let rows: Rows, name = p.what;
  if (p.what === "profit-and-loss") {
    const x = chosen(c, q), r = await loadProfit(db, c, x), two = !!x.before, h = r.headline, line = (t: string, a: number, b: number): Rows[number] => ["", "", t, pounds(a), ...(two ? [pounds(b)] : [])]; name += `-${x.from}-to-${x.to}`;
    rows = [["Section", "Code", "Account", `${ukDate(x.from)} to ${ukDate(x.to)}`, ...(x.before ? [`${ukDate(x.before.from)} to ${ukDate(x.before.to)}`] : [])], ...block("Income", r.income, two), ...block("Cost of sales", r.cost_of_sales, two), line("Gross profit", h.now.gross, h.before.gross), ...block("Other income", r.other_income, two), ...block("Running costs", r.operating_expense, two), ...block("Other costs", r.other_expense, two), line("Net profit", h.now.profit, h.before.profit)];
  } else if (p.what === "balance-sheet") {
    const x = chosen(c, q), r = await loadBalance(db, c, x), two = !!x.before, h = r.headline; name += `-${x.to}`;
    rows = [["Section", "Code", "Account", ukDate(x.to), ...(x.before ? [ukDate(x.before.to)] : [])], ...block("Fixed assets", r.fixed_asset, two), ...block("Current assets", r.current_asset, two), ...block("Due within one year", r.current_liability, two), ...block("Due after one year", r.long_term_liability, two), ["", "", "Net assets", pounds(h.now.net_assets), ...(two ? [pounds(h.before.net_assets)] : [])], ...block("Capital and reserves", r.equity, two)];
  } else if (p.what === "vat-return" && id(q.return)) {
    const got = await db.from("vat_returns").select("start_date,end_date,status,box1,box2,box3,box4,box5,box6,box7,box8,box9").eq("company_id", c.id).eq("id", q.return!).maybeSingle(); if (got.error || !got.data) return new Response("Not found", { status: 404 });
    const r = vatReturnRow.pick({ start_date: true, end_date: true, status: true, box1: true, box2: true, box3: true, box4: true, box5: true, box6: true, box7: true, box8: true, box9: true }).parse(got.data), f = await loadFigures(db, c.id, q.return!), boxes = r.status === "open" ? f.boxes : [r.box1, r.box2, r.box3, r.box4, r.box5, r.box6, r.box7, r.box8, r.box9], entries: z.infer<typeof vatEntryRow>[] = []; name += `-${r.end_date}`;
    for (;;) { const more = await report(db, "vat_return_entries", { p_company: c.id, p_return: q.return, p_offset: entries.length, p_limit: 5000 }, vatEntryRow); entries.push(...more); if (!more.length || entries.length >= more[0]!.total_rows) break; }
    rows = [["VAT return", `${ukDate(r.start_date)} to ${ukDate(r.end_date)}`, r.status === "approved" ? "Approved" : "Not approved"], ...VAT_BOXES.map((n, i): Rows[number] => [i + 1, n, pounds(boxes[i])]), [], ["Tax point", "Journal", "Entry", "Name", "VAT", "VAT box", "Value box", "Value", "VAT amount"], ...entries.map((e): Rows[number] => [ukDate(e.tax_point), e.journal_number, e.description, e.contact, e.vat_name, e.vat ? e.vat_box : null, e.value_box, pounds(e.net), pounds(e.vat)])];
  } else if (p.what === "statement" && id(q.contact) && (q.side === "sales" || q.side === "purchases")) {
    const got = await db.from("contacts").select("name").eq("company_id", c.id).eq("id", q.contact!).maybeSingle(); if (got.error || !got.data) return new Response("Not found", { status: 404 }); name += `-${d.to}`;
    rows = [["Date", "Details", "Reference", "Charged", "Paid or credited", "Balance"], ...(await report(db, "contact_statement", { p_company: c.id, p_contact: q.contact, p_side: q.side, p_from: d.from, p_to: d.to }, statementRow)).map((r): Rows[number] => [ukDate(r.entry_date), r.description, r.reference, pounds(r.charge), pounds(r.payment), pounds(r.balance)])];
  } else if (p.what === "unused-credits") {
    name += `-${d.to}`; rows = [["Side", "Number", "Name", "Date", "Total", "Not used"], ...(await report(db, "unused_credits", { p_company: c.id, p_date: d.to }, unusedRow)).map((r): Rows[number] => [r.side === "sales" ? "Customer" : "Supplier", r.number, r.contact, ukDate(r.item_date), pounds(r.total), pounds(r.remaining)])];
  } else if (p.what === "ledger") {
    if (role !== "owner" && role !== "accountant") return new Response("Only owners and accountants can export the ledger.", { status: 403 });
    rows = [["Journal", "Line", "Date", "Source", "Description", "Code", "Account", "Name", "Note", "Debit", "Credit", "Tax point", "VAT code", "VAT value", "VAT amount"]]; name += `-${d.from}-to-${d.to}`; let after = 0;
    for (;;) { const more = await report(db, "export_lines", { p_company: c.id, p_from: d.from, p_to: d.to, p_after: after, p_limit: 1000 }, exportRow); if (!more.length) break; for (const r of more) rows.push([r.journal_number, r.line_no, ukDate(r.journal_date), SOURCES[r.source], r.description, r.account_code, r.account_name, r.contact, r.note, pounds(r.debit), pounds(r.credit), r.tax_point && ukDate(r.tax_point), r.vat_code, pounds(r.vat_net), pounds(r.vat_amount)]); after = more.at(-1)!.journal_number; }
  } else return new Response("Not found", { status: 404 });
  return new Response(writeCsv(rows), { headers: { "content-type": "text/csv; charset=utf-8", "content-disposition": `attachment; filename="${name}.csv"`, "cache-control": "private, no-store" } });
}
