/* TEST ONLY. A small stand-in for Supabase's login and data services, for machines that can't run Supabase itself.
 * Data requests run on a real Postgres with the real migrations, as the signed-in user, so the security rules are the real ones.
 * Login is imitated: this does not prove that Supabase Auth itself is set up correctly. Never expose it to a network. */
import { createHmac, randomBytes, randomUUID, scryptSync, timingSafeEqual } from "node:crypto";
import http from "node:http";
import pg from "pg";

const PORT = 54421, SECRET = randomBytes(32), db = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL ?? "postgres://postgres@127.0.0.1:54329/ledger_e2e", max: 8 });
pg.types.setTypeParser(20, Number); pg.types.setTypeParser(1082, String);
const b64 = (v) => Buffer.from(v).toString("base64url"), sign = (s) => createHmac("sha256", SECRET).update(s).digest("base64url");
const refresh = new Map(), sessions = new Map(), factors = new Map(), mail = [], sent = new Map(), links = new Map(), last = { down: 0 };
const hash = (p, salt = randomBytes(16)) => `${salt.toString("hex")}:${scryptSync(p, salt, 32).toString("hex")}`;
const same = (p, h) => { const [s, k] = h.split(":"); return timingSafeEqual(scryptSync(p, Buffer.from(s, "hex"), 32), Buffer.from(k, "hex")); };
const A32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
export function totp(secret, at = Date.now()) { let bits = ""; for (const c of secret) bits += A32.indexOf(c).toString(2).padStart(5, "0"); const key = Buffer.from(bits.match(/.{8}/g).map((x) => parseInt(x, 2))), n = Buffer.alloc(8); n.writeBigInt64BE(BigInt(Math.floor(at / 30000))); const h = createHmac("sha1", key).update(n).digest(), o = h[19] & 15; return String((h.readUInt32BE(o) & 0x7fffffff) % 1e6).padStart(6, "0"); }
class Oops extends Error { constructor(status, code, msg) { super(msg ?? code); this.status = status; this.code = code; } }
const pub = (u) => ({ id: u.id, aud: "authenticated", role: "authenticated", email: u.email, email_confirmed_at: u.email_confirmed_at, app_metadata: {}, user_metadata: u.raw_user_meta_data, created_at: u.created_at, factors: (factors.get(u.id) ?? []).map(({ secret, ...f }) => (void secret, f)) });
const byEmail = async (e) => (await db.query("select * from auth.users where email = $1", [e])).rows[0], byId = async (i) => (await db.query("select * from auth.users where id = $1", [i])).rows[0];
async function session(u, aal = "aal1", sid = randomUUID()) {
  const now = Math.floor(Date.now() / 1000), body = `${b64('{"alg":"HS256","typ":"JWT"}')}.${b64(JSON.stringify({ sub: u.id, email: u.email, role: "authenticated", aud: "authenticated", aal, session_id: sid, iat: now, exp: now + 3600, amr: [{ method: "password", timestamp: now }] }))}`, r = randomUUID();
  await db.query("insert into auth.sessions (id, user_id) values ($1, $2) on conflict do nothing", [sid, u.id]); sessions.set(sid, u.id); refresh.set(r, { id: u.id, aal, sid }); return { access_token: `${body}.${sign(body)}`, token_type: "bearer", expires_in: 3600, expires_at: now + 3600, refresh_token: r, user: pub(u) };
}
function claims(req) { const t = (req.headers.authorization ?? "").replace("Bearer ", ""), [h, p, s] = t.split("."); if (!s || sign(`${h}.${p}`) !== s) return null; const c = JSON.parse(Buffer.from(p, "base64url")); return c.exp > Date.now() / 1000 && sessions.has(c.session_id) ? c : null; }
function send(kind, u) { const t = randomBytes(24).toString("hex"); links.set(t, { id: u.id, kind }); mail.push({ to: u.email, type: kind, token_hash: t }); }

/* A recovery code deletes rows from Supabase's own tables, so this stand-in must notice. It only drops what it knew before it asked, so a login made in the meantime is safe. */
async function notice() { const known = new Set([...sessions.keys(), ...[...factors.values()].flat().map((x) => x.id)]); const f = new Set((await db.query("select id from auth.mfa_factors")).rows.map((x) => x.id)), s = new Set((await db.query("select id from auth.sessions")).rows.map((x) => x.id)); for (const [u, l] of factors) factors.set(u, l.filter((x) => f.has(x.id) || !known.has(x.id))); for (const k of sessions.keys()) if (known.has(k) && !s.has(k)) sessions.delete(k); }
async function auth(req, path, body, url) {
  await notice(); const c = claims(req), user = async () => { if (!c) throw new Oops(401, "no_authorization"); return byId(c.sub); };
  if (path === "/signup") { const old = await byEmail(body.email.toLowerCase()); if (old) return pub({ ...old, id: randomUUID() }); const u = (await db.query("insert into auth.users (email, encrypted_password, raw_user_meta_data) values ($1, $2, $3) returning *", [body.email.toLowerCase(), hash(body.password), body.data ?? {}])).rows[0]; send("email", u); return pub(u); }
  if (path === "/token" && url.searchParams.get("grant_type") === "password") { const u = await byEmail(body.email.toLowerCase()); if (!u || !same(body.password, u.encrypted_password)) throw new Oops(400, "invalid_credentials"); if (!u.email_confirmed_at) throw new Oops(400, "email_not_confirmed"); return session(u); }
  if (path === "/token") { const r = refresh.get(body.refresh_token); if (!r || !sessions.has(r.sid)) throw new Oops(400, "refresh_token_not_found"); refresh.delete(body.refresh_token); return session(await byId(r.id), r.aal, r.sid); }
  if (path === "/verify") { const l = links.get(body.token_hash); if (!l || l.kind !== body.type) throw new Oops(403, "otp_expired"); links.delete(body.token_hash); await db.query("update auth.users set email_confirmed_at = coalesce(email_confirmed_at, now()) where id = $1", [l.id]); return session(await byId(l.id)); }
  if (path === "/recover") { const u = await byEmail(body.email.toLowerCase()); if (u) send("recovery", u); return {}; }
  if (path === "/resend") { const u = await byEmail(body.email.toLowerCase()); if (u && !u.email_confirmed_at) send("email", u); return {}; }
  if (path === "/logout") { if (c) for (const [s, u] of sessions) if (u === c.sub && (url.searchParams.get("scope") === "others" ? s !== c.session_id : s === c.session_id)) sessions.delete(s); return null; }
  if (path === "/user" && req.method === "GET") return pub(await user());
  if (path === "/user") { const u = await user(); if ((factors.get(u.id) ?? []).some((f) => f.status === "verified") && c.aal !== "aal2") throw new Oops(401, "insufficient_aal"); if (same(body.password, u.encrypted_password)) throw new Oops(422, "same_password"); await db.query("update auth.users set encrypted_password = $2 where id = $1", [u.id, hash(body.password)]); return pub(u); }
  if (path === "/factors") { const u = await user(), secret = Array.from(randomBytes(32), (x) => A32[x & 31]).join(""), f = { id: randomUUID(), factor_type: "totp", friendly_name: body.friendly_name, status: "unverified", created_at: new Date().toISOString(), updated_at: new Date().toISOString(), secret }; await db.query("insert into auth.mfa_factors (id, user_id) values ($1, $2)", [f.id, u.id]); factors.set(u.id, [...(factors.get(u.id) ?? []), f]); return { id: f.id, type: "totp", totp: { qr_code: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M1 1h3v3H1zM6 1h3v3H6zM1 6h3v3H1zM5 5h1v1H5zM7 7h2v2H7z"/></svg>', secret, uri: `otpauth://totp/test?secret=${secret}` } }; }
  const m = /^\/factors\/([^/]+)(\/challenge|\/verify)?$/.exec(path);
  if (m) { const u = await user(), list = factors.get(u.id) ?? [], f = list.find((x) => x.id === m[1]); if (!f) throw new Oops(404, "mfa_factor_not_found"); if (req.method === "DELETE") { factors.set(u.id, list.filter((x) => x !== f)); return { id: f.id }; } if (m[2] === "/challenge") return { id: randomUUID(), type: "totp", expires_at: Math.floor(Date.now() / 1000) + 300 }; if (![0, -30000].some((d) => totp(f.secret, Date.now() + d) === body.code)) throw new Oops(422, "mfa_verification_failed"); f.status = "verified"; return session(u, "aal2", c.session_id); }
  throw new Oops(404, "not_found");
}
/* Like Supabase, never more than 1,000 rows, and no word about the rest. */
const part = (url) => ` limit ${Math.min(1000, Number(url.searchParams.get("limit") ?? 1000))} offset ${Number(url.searchParams.get("offset") ?? 0)}`;
const id = (x) => { if (!/^[a-z_][a-z0-9_]*$/.test(x)) throw new Oops(400, "PGRST100"); return `"${x}"`; };
async function rest(req, path, body, url) {
  const c = claims(req), k = await db.connect();
  try {
    await k.query("begin"); await k.query("select set_config('role', $1, true), set_config('request.jwt.claims', $2, true)", [c ? "authenticated" : "anon", JSON.stringify(c ?? { role: "anon" })]);
    let out; const fn = /^\/rpc\/([a-z_]+)$/.exec(path);
    if (fn) { const ns = req.headers["content-profile"]; if (ns !== "api" && ns !== "gate") throw new Oops(404, "PGRST202"); const a = Object.entries(body ?? {}), info = (await db.query("select p.proretset s, (select json_object_agg(n, format_type(t, null)) from unnest(p.proargnames[1:pronargs], p.proargtypes::oid[]) x(n, t)) t from pg_proc p where p.pronamespace = $2::regnamespace and p.proname = $1", [fn[1], ns])).rows[0], set = info?.s, r = await k.query(`select ${set ? "*" : "x as v"} from ${ns}.${id(fn[1])}(${a.map(([n], i) => `${id(n)} := $${i + 1}`).join(", ")}) x${set ? part(url) : ""}`, a.map(([n, v]) => (info?.t?.[n] === "jsonb" && v !== null ? JSON.stringify(v) : v))); out = set ? r.rows : r.rows[0]?.v ?? null; }
    else { const args = [], where = []; let order = ""; for (const [key, v] of url.searchParams) { if (["select", "limit", "offset"].includes(key)) continue; if (key === "order") { order = ` order by ${id(v.split(".")[0])}${v.split(".")[1] === "desc" ? " desc" : ""}`; continue; } if (v === "is.null") where.push(`${id(key)} is null`); else if (v.startsWith("eq.")) { args.push(v.slice(3)); where.push(`${id(key)}::text = $${args.length}`); } else if (v.startsWith("in.(")) { args.push(v.slice(4, -1).split(",").map((x) => x.replace(/^"|"$/g, ""))); where.push(`${id(key)}::text = any($${args.length})`); } else throw new Oops(400, "PGRST100"); }
      const sel = url.searchParams.get("select"); out = (await k.query(`select ${sel === "*" ? "*" : sel.split(",").map(id).join(", ")} from public.${id(path.slice(1))}${where.length ? " where " + where.join(" and ") : ""}${order}${part(url)}`, args)).rows; }
    await k.query("commit"); return out;
  } catch (e) { await k.query("rollback"); throw e; } finally { k.release(); }
}
http.createServer(async (req, res) => {
  const url = new URL(req.url, "http://x"), reply = (s, v) => { res.writeHead(s, { "content-type": "application/json" }); res.end(v === null && s === 204 ? undefined : JSON.stringify(v)); };
  let raw = ""; for await (const x of req) raw += x; const body = raw ? JSON.parse(raw) : {};
  try {
    if (url.pathname === "/_test/mail") return reply(200, mail);
    if (url.pathname === "/_test/sent") return reply(200, [...sent.values()]);
    /* A stand-in for Resend. It refuses anything to "refuse@", and sends each key once. */
    if (url.pathname === "/resend/emails") { if (req.headers.authorization !== "Bearer re_test_key_only") return reply(401, {}); if (body.to[0].startsWith("refuse@")) return reply(422, {}); const k = req.headers["idempotency-key"], old = sent.get(k); if (old) return reply(200, { id: old.id }); const m = { id: `re_${sent.size + 1}`, ...body }; sent.set(k, m); return reply(200, { id: m.id }); }
    if (url.pathname === "/_test/down") { last.down = body.requests; return reply(200, {}); }
    if (url.pathname.startsWith("/auth/v1")) { const v = await auth(req, url.pathname.slice(8), body, url); return reply(v === null ? 204 : 200, v); }
    if (url.pathname.startsWith("/rest/v1")) { const v = await rest(req, url.pathname.slice(8), body, url); if (url.pathname.includes("/rpc/") && last.down > 0) { last.down--; req.socket.destroy(); return; } if ((req.headers.accept ?? "").includes("vnd.pgrst.object")) return v.length === 1 ? reply(200, v[0]) : reply(406, { code: "PGRST116", details: `The result contains ${v.length} rows`, message: "Cannot coerce the result to a single JSON object" }); return reply(200, v); }
    reply(200, { ok: true });
  } catch (e) { if (e instanceof Oops) return reply(e.status, { code: e.code, error_code: e.code, msg: e.message, message: e.message }); reply(e.code === "42501" ? 403 : 400, { code: e.code, message: e.message, details: e.detail ?? null, hint: null }); }
}).listen(PORT, "127.0.0.1", () => console.log("stand-in ready"));
