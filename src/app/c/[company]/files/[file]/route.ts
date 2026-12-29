import { z } from "zod";
import { requireCompany } from "@/lib/auth";

/** Opens an attachment. PDFs and pictures show in the browser; everything else downloads. */
export async function GET(_: Request, { params }: { params: Promise<{ company: string; file: string }> }) {
  const p = await params, { company: c, db } = await requireCompany(p.company, ""); if (!z.uuid().safeParse(p.file).success) return new Response("Not found", { status: 404 });
  const { data, error } = await db.schema("api").rpc("read_attachment", { p_company: c.id, p_attachment: p.file }); if (error) return new Response("Not found", { status: 404 }); const a = z.object({ name: z.string(), type: z.string(), data: z.string() }).parse(data), show = a.type === "application/pdf" || a.type.startsWith("image/");
  return new Response(Buffer.from(a.data, "base64"), { headers: { "content-type": a.type, "content-disposition": `${show ? "inline" : "attachment"}; filename="${a.name.replace(/[^\x20-\x7e]|["\\]/g, "_")}"; filename*=UTF-8''${encodeURIComponent(a.name)}`, "x-content-type-options": "nosniff", "cache-control": "private, no-store" } });
}
