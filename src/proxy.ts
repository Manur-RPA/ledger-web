import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { env } from "@/lib/env";
import { log, plainPath } from "@/lib/log";
import { clientIp, Limiter } from "@/lib/rate-limit";

const limiter = new Limiter(), PER_MINUTE = 600;
const SIGNED_IN = /^\/(c|companies|account|staff)(\/|$)/;
/** Runs before every page: gives the request a number, limits floods, keeps the login fresh, turns away visitors who aren't signed in, sets the security policy and writes one log line.
 *  It isn't the only lock. src/lib/auth.ts checks the login, two-step and company again on every page, and the database checks every row and action. */
export async function proxy(request: NextRequest) {
  const { url, key, site, proxies, scale } = env(), ref = crypto.randomUUID().slice(0, 8), path = request.nextUrl.pathname, about = { ref, method: request.method, path: plainPath(path) };
  const wait = limiter.hit(clientIp(request.headers.get("x-forwarded-for"), proxies), PER_MINUTE * scale, 60);
  if (wait) { log("warn", "too_many_requests", about); return new NextResponse("Too many requests. Wait a minute, then try again.", { status: 429, headers: { "retry-after": String(wait), "content-type": "text/plain; charset=utf-8", "cache-control": "no-store", "x-request-id": ref } }); }
  // Other software has no cookies, page or login, so it needs none of what follows. The API checks its key itself.
  if (path.startsWith("/api/")) {
    if (site.startsWith("https:") && request.headers.get("x-forwarded-proto")?.split(",").at(-1)?.trim() === "http") return NextResponse.json({ error: { code: "bad_request", message: "Use https. A key sent over http may have been seen, so replace it.", reference: ref } }, { status: 400, headers: { "cache-control": "no-store" } });
    const headers = new Headers(request.headers); headers.set("x-request-id", ref); headers.delete("cookie"); log("info", "api_request", about); return NextResponse.next({ request: { headers } });
  }
  const nonce = btoa(crypto.randomUUID()), dev = process.env.NODE_ENV === "development";
  const csp = ["default-src 'self'", `script-src 'self' 'nonce-${nonce}' 'strict-dynamic'${dev ? " 'unsafe-eval'" : ""}`, "style-src 'self' 'unsafe-inline'", "img-src 'self' data:", "font-src 'self'", `connect-src 'self'${dev ? " ws:" : ""}`,
    "object-src 'none'", "base-uri 'none'", "form-action 'self'", "frame-ancestors 'none'"].join("; ");
  const headers = new Headers(request.headers); headers.set("x-nonce", nonce); headers.set("content-security-policy", csp); headers.set("x-request-id", ref);
  let response = NextResponse.next({ request: { headers } });
  const client = createServerClient(url, key, {
    cookieOptions: { httpOnly: true, secure: site.startsWith("https:"), sameSite: "lax", path: "/" },
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        list.forEach(({ name, value }) => request.cookies.set(name, value));
        headers.set("cookie", request.cookies.toString()); response = NextResponse.next({ request: { headers } });
        list.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
      },
    },
  });
  const { data } = await client.auth.getClaims();
  if (!data?.claims && SIGNED_IN.test(path) && request.method === "GET") { const to = new URL("/login", site); to.searchParams.set("next", path + request.nextUrl.search); const away = NextResponse.redirect(to); response.cookies.getAll().forEach((c) => away.cookies.set(c)); response = away; }
  if (!request.headers.get("next-router-prefetch")) log("info", "request", { ...about, signedIn: !!data?.claims, sent: response.status });
  response.headers.set("content-security-policy", csp); response.headers.set("cache-control", "private, no-store"); response.headers.set("x-request-id", ref);
  return response;
}
export const config = { matcher: ["/((?!_next/static|_next/image|favicon.ico).*)"] };
