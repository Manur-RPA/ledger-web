import { z } from "zod";
import { currentUser } from "@/lib/auth";
import { env } from "@/lib/env";
import { dbFailure } from "@/lib/errors";
import { attachmentKind, keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";
import { MAX_FILE, refuse, typeOf } from "@/lib/upload";

/** A refusal is an ordinary answer, as it is for server actions. Only a request that should never happen gets an error status. */
const no = (error: string, status = 200) => Response.json({ error }, { status });
/** Receives one attachment. A route, because server actions stop at 3 MB. The origin check does what Next.js does for server actions. */
export async function POST(req: Request, { params }: { params: Promise<{ company: string }> }) {
  if (req.headers.get("origin") !== new URL(env().site).origin) return no("Reload the page and try again.", 403);
  if (!(await currentUser())?.twoStep) return no("Sign in again, then add the file.", 401); if (Number(req.headers.get("content-length") ?? 0) > MAX_FILE + 100_000) return no("The file is larger than 10 MB.", 413);
  let f: FormData; try { f = await req.formData(); } catch { return no("The file didn't arrive complete. Try again."); }
  const file = f.get("file"), p = z.object({ company: z.uuid(), kind: attachmentKind, record: z.uuid(), key: keySchema }).safeParse({ company: (await params).company, kind: f.get("kind"), record: f.get("record"), key: f.get("key") }); if (!p.success || !(file instanceof File)) return no("Reload the page and try again."); const bad = refuse(file); if (bad) return no(bad);
  const { error } = await (await supabase()).schema("api").rpc("add_attachment", { p_key: p.data.key, p_company: p.data.company, p_kind: p.data.kind, p_record: p.data.record, p_name: file.name, p_type: typeOf(file.name), p_data: Buffer.from(await file.arrayBuffer()).toString("base64") });
  if (error) { const r = dbFailure(error); return no(r.ok ? "" : r.error); } return Response.json({ ok: true });
}
