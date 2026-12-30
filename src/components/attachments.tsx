import { z } from "zod";
import { AddFiles, RemoveFile } from "@/components/attachment-forms";
import { H2, num, Table } from "@/components/ui/misc";
import { ukTime } from "@/lib/format";
import type { Db } from "@/lib/ledger";
import { attachmentRow, type AttachmentKind, type Role } from "@/lib/schemas";
import { sizeText } from "@/lib/upload";

/** The files on one record: a bill, a receipt, a payment, a journal, a contact or a VAT return. */
export async function Attachments({ db, company, kind, record, role, user }: { db: Db; company: string; kind: AttachmentKind; record: string; role: Role; user: string }) {
  const { data, error } = await db.from("attachments").select(Object.keys(attachmentRow.shape).join(",")).eq("company_id", company).eq("kind", kind).eq("record_id", record).is("removed_at", null).order("uploaded_at"); if (error) throw new Error("The files could not be loaded."); const rows = z.array(attachmentRow).parse(data), edits = role !== "readonly";
  return <section className="print:hidden"><H2>Attachments</H2>{rows.length ? <Table head={["File", ">Size", "Added", ""]}>{rows.map((a) => <tr key={a.id}><td className="break-all"><a className="text-brand underline" href={`/c/${company}/files/${a.id}`} target="_blank" rel="noopener">{a.file_name}</a></td><td className={num}>{sizeText(a.size)}</td><td className="whitespace-nowrap">{ukTime(a.uploaded_at)}</td><td>{edits && (role !== "bookkeeper" || a.uploaded_by === user) && <RemoveFile company={company} id={a.id} name={a.file_name} />}</td></tr>)}</Table> : !edits && <p className="text-soft">No files yet.</p>}{edits && <div className={`card p-5 ${rows.length ? "mt-3" : ""}`}>{!rows.length && <p className="mb-3 text-soft">No files yet.</p>}<AddFiles company={company} kind={kind} record={record} /></div>}</section>;
}
