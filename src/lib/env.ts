import { z } from "zod";

const parsed = z.object({ url: z.url(), key: z.string().min(20), site: z.url().transform((v) => v.replace(/\/$/, "")) }).safeParse({
  url: process.env.NEXT_PUBLIC_SUPABASE_URL,
  key: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
  site: process.env.SITE_URL,
});

export function env() {
  if (!parsed.success) throw new Error("Settings are missing. Copy .env.example to .env.local and fill in every value.");
  return parsed.data;
}
