/* Which earlier dates to put beside a report. Only dates: every amount comes from the database. */
export type Against = "none" | "period" | "year";
export const AGAINST: [Against, string][] = [["none", "Nothing"], ["period", "The period before"], ["year", "The same dates last year"]];
const at = (d: string) => new Date(`${d}T00:00:00Z`), text = (d: Date) => d.toISOString().slice(0, 10), DAY = 86_400_000;
export const addDays = (d: string, n: number) => text(new Date(at(d).getTime() + n * DAY));
/** Moves a date by whole months. The last day of a month stays the last day; 31 March back one month is 28 or 29 February. */
export function addMonths(d: string, n: number) {
  const x = at(d), last = addDays(d, 1).endsWith("-01"), y = x.getUTCFullYear(), m = x.getUTCMonth() + n, end = new Date(Date.UTC(y, m + 1, 0));
  return last || x.getUTCDate() > end.getUTCDate() ? text(end) : text(new Date(Date.UTC(y, m, x.getUTCDate())));
}
/** Whole months step back by the same number of months. Other ranges step back by the same number of days. */
export function earlier(from: string, to: string, against: Against): { from: string; to: string } | null {
  if (against === "none") return null; if (against === "year") return { from: addMonths(from, -12), to: addMonths(to, -12) };
  if (from.endsWith("-01") && addDays(to, 1).endsWith("-01")) { const n = (Number(to.slice(0, 4)) - Number(from.slice(0, 4))) * 12 + Number(to.slice(5, 7)) - Number(from.slice(5, 7)) + 1; return { from: addMonths(from, -n), to: addDays(from, -1) }; }
  return { from: addDays(from, -(Math.round((at(to).getTime() - at(from).getTime()) / DAY) + 1)), to: addDays(from, -1) };
}
export const readAgainst = (v: string): Against => (v === "period" || v === "year" ? v : "none");
