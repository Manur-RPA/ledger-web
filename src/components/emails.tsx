import { EmailForm } from "@/components/email-form";
import { H2, Table, Tag } from "@/components/ui/misc";
import { emailReady } from "@/lib/email";
import { ukTime } from "@/lib/format";
import { report, type Db } from "@/lib/ledger";
import { emailRow, type EmailKind } from "@/lib/schemas";

const WHAT: Record<EmailKind, string> = { invoice: "Invoice", credit_note: "Credit note", quote: "Quote", reminder: "Reminder" }, STATUS = { sending: ["Not confirmed", "pick"], sent: ["Sent", "good"], failed: ["Failed", "bad"] } as const;
/** Buttons to email a record, and a list of what has gone out. */
export async function Emails({ db, company, record, contact, kinds, edits }: { db: Db; company: string; record: string; contact: string | null; kinds: EmailKind[]; edits: boolean }) {
  const [sent, who] = await Promise.all([report(db, "list_emails", { p_company: company, p_record: record }, emailRow), contact ? db.from("contacts").select("email").eq("company_id", company).eq("id", contact).maybeSingle() : null]), to = typeof who?.data?.email === "string" ? who.data.email : "";
  if (!sent.length && (!edits || !kinds.length)) return null;
  return <><H2>Email</H2>{edits && kinds.length > 0 && (emailReady() ? <div className="mb-3 flex flex-wrap items-start gap-2.5">{kinds.map((k) => <EmailForm key={k} company={company} record={record} kind={k} to={to} />)}</div> : <p className="mb-3 text-soft">Email isn&apos;t set up yet, so print this or save it as a PDF instead.</p>)}
    {sent.length > 0 && <Table head={["When", "What", "To", "By", ""]}>{sent.map((e) => <tr key={e.id}><td className="whitespace-nowrap">{ukTime(e.created_at)}</td><td>{WHAT[e.kind]}</td><td className="break-all">{e.to_email}</td><td>{e.sent_by_name}</td><td><Tag tone={STATUS[e.status][1]}>{STATUS[e.status][0]}</Tag></td></tr>)}</Table>}</>;
}
