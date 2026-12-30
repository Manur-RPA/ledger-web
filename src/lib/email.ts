import "server-only";
import { env } from "@/lib/env";
import { log } from "@/lib/log";

type Message = { to: string; subject: string; html: string; text: string; name?: string; reply?: string | null; key: string; file?: { name: string; data: Buffer } };
export type Sent = { ok: true; id: string } | { ok: false; code: string };
export const emailReady = () => !!(env().resend && env().from);
/** A name safe to put before an address in a header. */
const plain = (v: string) => v.replace(/[^\p{L}\p{N} .'&-]/gu, "").trim().slice(0, 70);
/** Sends through Resend. The same key within a day never sends twice, so a retry is safe. */
export async function sendEmail(m: Message): Promise<Sent> {
  const { resend, from, resendUrl } = env(); if (!resend || !from) return { ok: false, code: "not_set_up" };
  try {
    const r = await fetch(`${resendUrl ?? "https://api.resend.com"}/emails`, { method: "POST", signal: AbortSignal.timeout(20_000), headers: { authorization: `Bearer ${resend}`, "content-type": "application/json", "idempotency-key": m.key },
      body: JSON.stringify({ from: m.name ? `"${plain(m.name)}" <${from}>` : from, to: [m.to], subject: m.subject.replace(/[\r\n]+/g, " ").slice(0, 200), html: m.html, text: m.text, ...(m.reply ? { reply_to: m.reply } : {}), ...(m.file ? { attachments: [{ filename: m.file.name, content: m.file.data.toString("base64") }] } : {}) }) });
    const body: unknown = await r.json().catch(() => null), id = body && typeof body === "object" && "id" in body ? String(body.id) : "";
    if (r.ok && id) return { ok: true, id }; log("error", "email_refused", { status: r.status }); return { ok: false, code: `http_${r.status}` };
  } catch { log("error", "email_failed"); return { ok: false, code: "no_answer" }; }
}
export const emailProblem = (code: string) => (code === "not_set_up" ? "Email isn't set up yet. Ask whoever runs the app to add the Resend settings." : code === "http_429" ? "The email service is busy. Wait a minute, then try again." : ["http_401", "http_403"].includes(code) ? "The email service refused our settings. The key or the sending address needs checking." : code === "http_422" ? "The email service didn't accept that address. Check it and try again." : "The email could not be sent. Try again in a minute.");
