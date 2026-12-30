"use server";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireCompany } from "@/lib/auth";
import { APP_NAME } from "@/lib/config";
import { emailProblem, emailReady, sendEmail } from "@/lib/email";
import { letter, recordEmail } from "@/lib/email-content";
import { env } from "@/lib/env";
import { dbFailure, type Result } from "@/lib/errors";
import { today } from "@/lib/format";
import { guard } from "@/lib/guard";
import { log } from "@/lib/log";
import { documentSheet, fileName, quoteSheet, type Sheet } from "@/lib/paper";
import { NoLetters, sheetPdf } from "@/lib/pdf";
import { DOCUMENT_COLUMNS, documentRow, emailKind, emailSchema, keySchema, QUOTE_COLUMNS, quoteRow } from "@/lib/schemas";
import { openItems } from "@/lib/trade";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; }, no = (error: string): Result => ({ ok: false, error }), bad = (e: z.ZodError): Result => no(e.issues[0]?.message ?? "Check what you entered.");
export async function emailRecord(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: z.uuid(), record: z.uuid(), kind: emailKind, to: emailSchema, message: z.string().trim().max(1000, "The message is too long (maximum 1,000 characters).") }).safeParse(Object.fromEntries(["key", "company", "record", "kind", "to", "message"].map((k) => [k, str(f, k)]))); if (!p.success) return bad(p.error); if (!emailReady()) return no(emailProblem("not_set_up"));
  const v = p.data, { db, company } = await requireCompany(v.company, "invoices"); let mail: { subject: string; html: string; text: string } | undefined, sheet: Sheet | null = null;
  if (v.kind === "quote") { const { data } = await db.from("quotes").select(QUOTE_COLUMNS).eq("company_id", v.company).eq("id", v.record).maybeSingle(), q = data && quoteRow.parse(data); if (q?.snapshot) sheet = quoteSheet(q); if (q?.snapshot) mail = recordEmail("quote", { ...q, date: q.quote_date, until: q.expires_on, company: q.snapshot.company, contact: q.snapshot.contact.name }, v.message); }
  else { const { data } = await db.from("documents").select(DOCUMENT_COLUMNS).eq("company_id", v.company).eq("id", v.record).maybeSingle(), d = data && documentRow.parse(data); if (d?.snapshot && d.number && d.contact_id) { sheet = documentSheet(d); const left = v.kind === "reminder" ? (await openItems(db, v.company, d.contact_id)).find((x) => x.id === d.id)?.remaining ?? 0 : d.total; mail = recordEmail(v.kind, { ...d, number: d.number, date: d.doc_date, until: d.due_date, company: d.snapshot.company, contact: d.snapshot.contact?.name ?? "" }, v.message, left, d.due_date < today()); } }
  const start = await db.schema("api").rpc("start_email", { p_key: v.key, p_company: v.company, p_kind: v.kind, p_record: v.record, p_to: v.to }); if (start.error) return dbFailure(start.error); if (!mail) return no("This could not be read. Reload the page and try again."); const id = z.uuid().parse(start.data);
  // Without a PDF the email still goes: every detail is in it.
  let file: { name: string; data: Buffer } | undefined; if (sheet) try { file = { name: fileName(sheet), data: await sheetPdf(sheet) }; } catch (e) { if (!(e instanceof NoLetters)) log("error", "pdf_failed", { kind: v.kind }); }
  const sent = await sendEmail({ to: v.to, ...mail, file, name: company.name, reply: company.email, key: id });
  // If this is a second press, the outcome is already recorded and this changes nothing.
  await db.schema("api").rpc("finish_email", { p_key: randomUUID(), p_company: v.company, p_email: id, p_sent: sent.ok, p_provider: sent.ok ? sent.id : null, p_problem: sent.ok ? null : sent.code });
  revalidatePath(`/c/${v.company}`, "layout"); return sent.ok ? { ok: true, message: `Sent to ${v.to}${file ? " with the PDF" : ". The PDF could not be made, so it wasn't attached"}.` } : no(emailProblem(sent.code));
}
/** The public contact form. A hidden box catches simple robots: they are told it worked. */
export async function sendMessage(f: FormData): Promise<Result> {
  const thanks: Result = { ok: true, message: "Thank you. Your message has been sent, and we will reply by email." }; if (str(f, "website")) return thanks;
  const p = z.object({ key: keySchema, name: z.string().trim().min(1, "Your name is required.").max(120, "Your name is too long."), email: emailSchema, message: z.string().trim().min(10, "Tell us a little more, in at least 10 characters.").max(3000, "The message is too long (maximum 3,000 characters).") }).safeParse(Object.fromEntries(["key", "name", "email", "message"].map((k) => [k, str(f, k)]))); if (!p.success) return bad(p.error);
  const stop = await guard("contact"); if (stop) return stop; const { support } = env(); if (!support || !emailReady()) return no("The contact form isn't switched on yet.");
  const v = p.data, sent = await sendEmail({ to: support, subject: `Website message from ${v.name}`, reply: v.email, key: v.key, ...letter({ heading: "Website message", intro: [v.message], facts: [["Name", v.name], ["Email", v.email]], company: { name: APP_NAME }, note: "Sent from the contact form. Reply to this email to answer." }) }); return sent.ok ? thanks : no(emailProblem(sent.code));
}
