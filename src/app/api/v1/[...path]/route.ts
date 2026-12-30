import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import { check, match, type Json } from "@/lib/api/spec";
import { env } from "@/lib/env";
import { log } from "@/lib/log";

export const dynamic = "force-dynamic";
/** 5 MB as Base64, with a little room. Everything else is far smaller. */
const MAX_FILE = 7_100_000, MAX_BODY = 200_000;
const outcome = z.object({ status: z.number(), body: z.unknown().optional(), code: z.string().optional(), message: z.string().optional(), limit: z.number().optional(), remaining: z.number().optional(), wait: z.number().optional(), company: z.string().optional(), sqlstate: z.string().optional() });

/** Reads up to a size and no further, whatever the sender claims. */
async function text(req: Request, max: number): Promise<string | null> {
  if (Number(req.headers.get("content-length") ?? 0) > max) return null; if (!req.body) return ""; const parts: Uint8Array[] = []; let size = 0;
  for await (const p of req.body as unknown as AsyncIterable<Uint8Array>) { size += p.length; if (size > max) return null; parts.push(p); } return Buffer.concat(parts).toString("utf8");
}
/** Every request from other software arrives here. This checks its shape, then passes the key to the database, which decides everything else. It has no cookies and no login. */
async function handle(req: Request, { params }: { params: Promise<{ path: string[] }> }): Promise<Response> {
  const ref = req.headers.get("x-request-id") ?? crypto.randomUUID().slice(0, 8), url = new URL(req.url), headers: Record<string, string> = { "x-request-id": ref, "cache-control": "no-store" };
  const no = (status: number, code: string, message: string, field?: string) => Response.json({ error: { code, message, ...(field ? { field } : {}), reference: ref } }, { status, headers });
  const bearer = /^Bearer (\S+)$/i.exec(req.headers.get("authorization") ?? "")?.[1], key = req.headers.get("x-api-key")?.trim() || bearer || "";
  if (!key) return no(401, "key_not_valid", "Send your key in the X-API-Key header, or as Authorization: Bearer.");
  const found = match(req.method, (await params).path);
  if (!("endpoint" in found)) { if (!found.methods.length) return no(404, "not_found", "There is nothing at this address."); headers.allow = found.methods.join(", "); return no(405, "method_not_allowed", `Use ${found.methods.join(" or ")} here.`); }
  const { endpoint: e, id } = found; let given: unknown = Object.fromEntries(url.searchParams);
  if (e.body) {
    if (url.search) return no(400, "bad_request", "Send the details in the body, not in the address."); if (!/^application\/json\b/i.test(req.headers.get("content-type") ?? "")) return no(400, "bad_request", "Set the Content-Type header to application/json.");
    const raw = await text(req, e.path.endsWith("/files") ? MAX_FILE : MAX_BODY); if (raw === null) return no(413, "too_large", "This is too big. A file can be up to 5 MB."); try { given = JSON.parse(raw); } catch { return no(400, "bad_request", "The body isn't valid JSON."); }
  } else if ([...url.searchParams.keys()].length !== new Set(url.searchParams.keys()).size) return no(400, "bad_request", "Send each part of the address once.");
  const input = check(e.body ?? e.query ?? [], given); if ("message" in input) return no(422, "invalid_input", String(input.message), String(input.field));
  // A visitor's connection: the database gives it one function, and nothing else.
  const { url: base, key: visitor, site } = env(), db = createClient(base, visitor, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await db.schema("gate").rpc("request", { p_token: key, p_op: e.op, p_id: id, p_input: input.value, p_idempotency: req.headers.get("idempotency-key"), p_ref: ref });
  const r = outcome.safeParse(data);
  if (error || !r.success) { log("error", "api_failed", { ref, op: e.op, code: error?.code ?? "shape" }); return no(503, "unavailable", "The service couldn't answer. Try again with the same Idempotency-Key."); }
  const v = r.data; if (v.sqlstate) log("error", "api_failed", { ref, op: e.op, code: v.sqlstate });
  if (v.limit !== undefined) { headers["x-ratelimit-limit"] = String(v.limit); headers["x-ratelimit-remaining"] = String(Math.max(0, v.remaining ?? 0)); } if (v.status === 429) headers["retry-after"] = String(v.wait ?? 3600);
  if (v.status >= 400) return no(v.status, v.code ?? "refused", v.message ?? "Refused.");
  return Response.json(inOrder(withLinks(v.body as Json, `${site}/c/${v.company}/${e.op.split(".")[0]}`, e.op), e.answer), { status: v.status, headers });
}
/** Adds the address where a person can open each invoice or bill. */
function withLinks(body: Json, base: string, op: string): Json {
  if (!/^(invoices|bills)\.(list|get|create)$/.test(op) || typeof body !== "object" || body === null || Array.isArray(body)) return body;
  return Array.isArray(body.data) ? { ...body, data: body.data.map((x) => ({ ...(x as { [k: string]: Json }), url: `${base}/${(x as { id: string }).id}` })) } : { ...body, url: `${base}/${body.id as string}` };
}
/** Puts the fields in the order that the guide shows, because people read these too. */
function inOrder(v: Json, like: Json): Json {
  if (Array.isArray(v)) return Array.isArray(like) && like.length ? v.map((x) => inOrder(x, like[0]!)) : v; if (typeof v !== "object" || v === null || typeof like !== "object" || like === null || Array.isArray(like)) return v;
  return Object.fromEntries([...new Set([...Object.keys(like).filter((k) => k in v), ...Object.keys(v)])].map((k) => [k, inOrder(v[k]!, like[k] ?? null)]));
}
export { handle as GET, handle as POST, handle as PUT, handle as PATCH, handle as DELETE };
