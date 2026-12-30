import { z } from "zod";

const blank = z.literal("").transform(() => undefined), text = (s: z.ZodType<string>) => z.union([blank, s]).optional();
const parsed = z.object({
  url: z.url(), key: z.string().min(20), site: z.url().transform((v) => v.replace(/\/$/, "")),
  resend: text(z.string().min(10)), from: text(z.email()), support: text(z.email()), resendUrl: text(z.url().refine((v) => ["127.0.0.1", "localhost"].includes(new URL(v).hostname))),
  proxies: z.coerce.number().int().min(1).max(5).catch(1), scale: z.coerce.number().min(1).max(1000).catch(1),
}).safeParse({
  url: process.env.NEXT_PUBLIC_SUPABASE_URL,
  key: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
  site: process.env.SITE_URL,
  resend: process.env.RESEND_API_KEY, from: process.env.EMAIL_FROM, support: process.env.SUPPORT_EMAIL, resendUrl: process.env.TEST_RESEND_URL,
  proxies: process.env.TRUSTED_PROXIES, scale: process.env.TEST_LIMIT_SCALE,
});

/** The server's settings. Never import this into a screen that runs in the browser. */
export function env() {
  if (!parsed.success) throw new Error("Settings are missing or wrong. Compare .env.local with .env.example.");
  return parsed.data;
}
