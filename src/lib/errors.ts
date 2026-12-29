import "server-only";

export type Result = { ok: true; message?: string; data?: Record<string, string> } | { ok: false; error: string };
type DbError = { code?: string; message: string; details?: string | null };

/** Our own refusals (P0001) carry a message written for users. Anything else is logged and shown as a reference number. */
export function dbFailure(e: DbError): Result {
  if (e.code === "P0001") return { ok: false, error: e.message };
  return unexpected("database", e.code ?? "unknown");
}
/** Logs a code, never the database's own text, because that can quote people's data. */
export function unexpected(area: string, code: string): Result {
  const ref = crypto.randomUUID().slice(0, 8);
  console.error(JSON.stringify({ level: "error", ref, area, code }));
  return { ok: false, error: `Something went wrong and nothing was saved. Try again. If it happens again, quote reference ${ref}.` };
}
