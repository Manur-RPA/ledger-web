/** Money is whole pence. These only read and show it; every total is worked out in the database. */
const MAX = 99_999_999_999;

/** "£1,234.50" as 123450. Null when it isn't an amount. */
export function parsePence(value: string): number | null {
  const v = value.trim().replace(/[£\s]/g, "");
  if (!/^(\d+|\d{1,3}(,\d{3})+)?(\.\d{1,2})?$/.test(v) || !/\d/.test(v)) return null;
  const [a = "", b = ""] = v.replaceAll(",", "").split("."), n = Number(a || 0) * 100 + Number(b.padEnd(2, "0"));
  return n <= MAX ? n : null;
}
/** 123450 as "1,234.50" */
export function formatPence(p: number): string {
  const n = Math.abs(p);
  return `${p < 0 ? "-" : ""}${Math.floor(n / 100).toString().replace(/\B(?=(\d{3})+$)/g, ",")}.${String(n % 100).padStart(2, "0")}`;
}
export const money = (p: number) => (p < 0 ? "-£" : "£") + formatPence(Math.abs(p));
/** Like parsePence, but a leading minus is allowed. */
export function parseSigned(value: string): number | null { const v = value.trim(), neg = v.startsWith("-"), n = parsePence(neg ? v.slice(1) : v); return n === null ? null : neg ? -n : n; }
/** "12.5" or "12.5%" as 1250 hundredths of a percent. */
export function parsePercent(value: string): number | null { const m = /^(\d{1,3})(?:\.(\d{1,2}))?%?$/.exec(value.trim()); if (!m) return null; const n = Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0")); return n <= 10_000 ? n : null; }
export const formatPercent = (bp: number) => String(bp / 100);
