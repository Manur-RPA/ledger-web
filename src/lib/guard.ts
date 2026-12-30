import "server-only";
import { createHash } from "node:crypto";
import { headers } from "next/headers";
import { env } from "@/lib/env";
import type { Result } from "@/lib/errors";
import { log } from "@/lib/log";
import { clientIp, Limiter } from "@/lib/rate-limit";

const limiter = new Limiter();
/** Tries allowed for one address, then for one person, and the minutes they cover. Supabase has its own limits behind these. */
const LIMITS = { "sign-in": [30, 10, 15], "sign-up": [20, 5, 60], "reset": [15, 4, 60], "code": [40, 10, 10], "contact": [5, 5, 60] } as const;
export type Guarded = keyof typeof LIMITS;
const name = (what: Guarded, who: string) => `${what}:${createHash("sha256").update(who).digest("base64url")}`;
/** Stops a person or address that tries too often. Returns the refusal to show, or null. */
export async function guard(what: Guarded, who?: string): Promise<Result | null> {
  const [byIp, byWho, minutes] = LIMITS[what], { scale, proxies } = env(), ip = clientIp((await headers()).get("x-forwarded-for"), proxies);
  const wait = Math.max(limiter.hit(name(what, `ip ${ip}`), byIp * scale, minutes * 60), who ? limiter.hit(name(what, `who ${who}`), byWho * scale, minutes * 60) : 0); if (!wait) return null;
  log("warn", "too_many_tries", { what }); return { ok: false, error: `Too many attempts. Try again in ${wait < 90 ? "a minute" : `${Math.ceil(wait / 60)} minutes`}.` };
}
/** A correct password starts the count again. */
export const forgive = (what: Guarded, who: string) => limiter.clear(name(what, `who ${who}`));
