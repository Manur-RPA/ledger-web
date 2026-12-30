"use server";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requirePassword, requireTwoStep } from "@/lib/auth";
import { APP_NAME } from "@/lib/config";
import { emailReady, sendEmail } from "@/lib/email";
import { letter } from "@/lib/email-content";
import { dbFailure, type Result } from "@/lib/errors";
import { guard } from "@/lib/guard";
import { log } from "@/lib/log";
import { keySchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

export async function makeRecoveryCodes(f: FormData): Promise<Result> {
  const p = keySchema.safeParse(f.get("key")); if (!p.success) return { ok: false, error: "Reload the page and try again." }; await requireTwoStep("/account");
  const { data, error } = await (await supabase()).schema("api").rpc("make_recovery_codes", { p_key: p.data }); if (error) return dbFailure(error); const { codes } = z.object({ codes: z.array(z.string()).nullable() }).parse(data);
  return codes ? { ok: true, data: { codes: codes.join(" ") } } : { ok: false, error: "Those codes were made, but they can't be shown again. Reload the page and make new ones." };
}
/** For someone who has given their password but lost their phone. The database counts wrong tries, and so does the server. */
export async function useRecoveryCode(f: FormData): Promise<Result> {
  const user = await requirePassword("/two-step"), code = z.string().trim().min(1, "Enter a recovery code.").max(60, "That code is not right.").safeParse(f.get("code")); if (!code.success) return { ok: false, error: code.error.issues[0]?.message ?? "Enter a recovery code." };
  const stop = await guard("code", `recovery ${user.id}`); if (stop) return stop; const { data, error } = await (await supabase()).schema("api").rpc("use_recovery_code", { p_code: code.data }); if (error) return dbFailure(error);
  if (data === "locked") return { ok: false, error: "Too many attempts. Try again in 15 minutes." }; if (data !== "ok") { log("warn", "recovery_code_wrong"); return { ok: false, error: "That code is not right. Each code works once, and making new codes stops the old ones." }; }
  log("warn", "recovery_code_used");
  if (emailReady()) await sendEmail({ to: user.email, subject: `A recovery code was used on your ${APP_NAME} account`, key: crypto.randomUUID(), ...letter({ heading: "A recovery code was used", intro: ["Someone signed in with your password and one of your recovery codes. Your old phone no longer gives codes for this account.", "If this was you, set up your new phone and make new recovery codes.", "If it wasn't you, change your password now and reply to this email."], facts: [], company: { name: APP_NAME } }) });
  redirect("/two-step");
}
