import "server-only";
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { env } from "@/lib/env";

/** Acts as the signed-in user. The app has no service key, so it can never do more than that user can. */
export async function supabase() {
  const jar = await cookies();
  return createServerClient(env().url, env().key, {
    cookieOptions: { httpOnly: true, secure: env().site.startsWith("https:"), sameSite: "lax", path: "/" },
    cookies: {
      getAll: () => jar.getAll(),
      setAll: (list) => { try { list.forEach(({ name, value, options }) => jar.set(name, value, options)); } catch { /* A page can't set cookies. src/proxy.ts refreshes them. */ } },
    },
  });
}
