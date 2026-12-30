/** One line of JSON for each event. Never pass an email address, a name, an amount or a token. */
export function log(level: "info" | "warn" | "error", event: string, more: Record<string, string | number | boolean> = {}) { process.stdout.write(`${JSON.stringify({ time: new Date().toISOString(), level, event, ...more })}\n`); }
/** A path without ids or tokens, so a log can't show which customer or company was opened. */
export const plainPath = (path: string) => path.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/gi, ":id").replace(/[0-9a-f]{24,}/gi, ":token").slice(0, 200);
