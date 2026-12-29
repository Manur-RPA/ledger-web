/* Sends files from the browser. The server and the database check them again. */
import type { AttachmentKind } from "@/lib/schemas";

export const FILE_TYPES: Record<string, string> = { pdf: "application/pdf", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", webp: "image/webp", csv: "text/csv", txt: "text/plain", xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document" };
export const ACCEPT = Object.keys(FILE_TYPES).map((x) => `.${x}`).join(","), MAX_FILE = 10 * 1024 * 1024;
export const typeOf = (name: string): string | undefined => FILE_TYPES[/\.([a-z0-9]+)$/i.exec(name)?.[1]?.toLowerCase() ?? ""];
export const sizeText = (n: number) => (n < 1024 ? `${n} bytes` : n < 1024 * 1024 ? `${Math.round(n / 1024)} KB` : `${(n / 1024 / 1024).toFixed(1)} MB`);
/** Null when the file can be sent. */
export const refuse = (f: { name: string; size: number }) => (!typeOf(f.name) ? `${f.name} can't be attached. Use PDF, JPG, PNG, WebP, Excel, Word, CSV or text.` : f.size > MAX_FILE ? `${f.name} is larger than 10 MB.` : f.size === 0 ? `${f.name} is empty.` : null);
/** Sends each file. Returns a message for each one that failed. */
export async function sendFiles(company: string, kind: AttachmentKind, record: string, files: File[]): Promise<string[]> {
  const failed: string[] = [];
  for (const file of files) {
    const no = refuse(file); if (no) { failed.push(no); continue; }
    const body = new FormData(); body.set("kind", kind); body.set("record", record); body.set("key", crypto.randomUUID()); body.set("file", file);
    try { const r = await fetch(`/c/${company}/files`, { method: "POST", body }), j: unknown = await r.json(); if (!(typeof j === "object" && j && "ok" in j)) failed.push(typeof j === "object" && j && "error" in j && typeof j.error === "string" ? j.error : `${file.name} could not be attached.`); } catch { failed.push(`${file.name} could not be attached. Check your connection and try again.`); }
  }
  return failed;
}
