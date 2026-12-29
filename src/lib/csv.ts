/* Reads bank statements saved as CSV. Used in the browser for the preview and on the server for the import, so both read a file the same way. */
export type DateOrder = "dmy" | "mdy" | "ymd";
/** Column numbers start at 0. header is the row with the column names, or -1. amount is one signed column; otherwise in and out are used. */
export type Mapping = { header: number; order: DateOrder; date: number; description: number[]; amount: number | null; in: number | null; out: number | null; balance: number | null; flip: boolean };
export type StatementRow = { date: string; description: string; amount: number; balance: number | null };
export const MAX_ROWS = 5000;

/** Splits text into cells. Handles quotes, line breaks inside quotes, and comma, semicolon or tab files. */
export function parseCsv(input: string): string[][] {
  const text = input.replace(/^\uFEFF/, ""), first = text.split(/\r?\n/, 1)[0] ?? "", sep = [",", ";", "\t"].sort((a, b) => first.split(b).length - first.split(a).length)[0]!, rows: string[][] = []; let row: string[] = [], cell = "", quoted = false;
  const end = () => { row.push(cell.trim()); cell = ""; }, line = () => { end(); if (row.some(Boolean)) rows.push(row); row = []; };
  for (let i = 0; i < text.length; i++) {
    const c = text[i]!;
    if (quoted) { if (c !== '"') cell += c; else if (text[i + 1] === '"') { cell += '"'; i++; } else quoted = false; }
    else if (c === '"' && !cell.trim()) { quoted = true; cell = ""; } else if (c === sep) end(); else if (c === "\n" || c === "\r") { if (c === "\r" && text[i + 1] === "\n") i++; line(); } else cell += c;
  }
  if (cell || row.length) line(); return rows;
}

const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
/** "28/12/2026", "28 Dec 26" or "2026-12-28 09:30" as 2026-12-28. Null when it isn't a real date in that order. */
export function readDate(value: string, order: DateOrder): string | null {
  const m = /^(\d{1,4})[/.\- ]([a-z]{3,9}|\d{1,2})[/.\- ,]+(\d{1,4})(?:[ T,]+\d{1,2}:\d{2}.*)?$/i.exec(value.trim()); if (!m) return null;
  const [, a = "", b = "", c = ""] = m, named = /[a-z]/i.test(b) ? MONTHS.indexOf(b.slice(0, 3).toLowerCase()) + 1 : null, iso = a.length === 4; if (iso !== (order === "ymd")) return null;
  let y = Number(iso ? a : c); const mo = named ?? Number(iso ? b : order === "mdy" ? a : b), d = Number(iso ? c : order === "mdy" && named === null ? b : a); if ((iso ? a : c).length === 2) y += 2000; else if ((iso ? a : c).length !== 4) return null;
  const s = `${y}-${String(mo).padStart(2, "0")}-${String(d).padStart(2, "0")}`, t = new Date(`${s}T00:00:00Z`); return Number.isNaN(t.getTime()) || !t.toISOString().startsWith(s) ? null : s;
}
/** "£1,234.56", "-12.5", "12.50-", "(12.50)", "12.50 DR" as pence. Null when it isn't an amount. An empty cell is 0. */
export function readAmount(value: string): number | null {
  let v = value.replace(/[£\s\u00a0]|GBP/gi, "").replace(/\u2212/g, "-"), sign = 1; if (!v || v === "-") return 0;
  if (/^\(.*\)$/.test(v)) { v = v.slice(1, -1); sign = -1; } if (/(dr|od)$/i.test(v)) { v = v.slice(0, -2); sign = -sign; } else if (/cr$/i.test(v)) v = v.slice(0, -2); if (/^[^-].*-$/.test(v)) v = `-${v.slice(0, -1)}`;
  const m = /^([+-]?)(\d+|\d{1,3}(?:,\d{3})+)?(?:\.(\d{1,2})0*)?$/.exec(v); if (!m || (!m[2] && !m[3])) return null; const n = Number((m[2] ?? "0").replaceAll(",", "")) * 100 + Number((m[3] ?? "").padEnd(2, "0")); return n > 999_999_999_999 ? null : (m[1] === "-" ? -sign : sign) * n || 0;
}

const find = (head: string[], ...tests: RegExp[]) => { for (const t of tests) { const i = head.findIndex((h) => t.test(h)); if (i >= 0) return i; } return null; };
/** Works out which column is which from the headings and the first rows. The person checks it before anything is saved. */
export function guess(rows: string[][]): Mapping {
  const orders: DateOrder[] = ["dmy", "mdy", "ymd"], dated = (r: string[] | undefined) => r?.findIndex((c) => orders.some((o) => readDate(c, o))) ?? -1;
  let header = rows.slice(0, 20).findIndex((r, i) => r.some((c) => /date/i.test(c)) && dated(r) < 0 && dated(rows[i + 1]) >= 0); const firstData = header >= 0 ? header + 1 : Math.max(0, rows.slice(0, 20).findIndex((r) => dated(r) >= 0)); if (header < 0) header = firstData - 1;
  const head = (header >= 0 ? rows[header] ?? [] : []).map((h) => h.toLowerCase()), data = rows.slice(firstData), sample = data[0] ?? [], date = find(head, /^(transaction|posting|completed|value)? ?date/, /date/) ?? Math.max(0, dated(sample));
  const dates = data.slice(0, 500).map((r) => r[date] ?? "").filter(Boolean), order = orders.map((o): [DateOrder, number] => [o, dates.filter((d) => readDate(d, o)).length]).sort((a, b) => b[1] - a[1])[0]?.[0] ?? "dmy";
  const paidIn = find(head, /(paid|money) ?in/, /^credit/, /credit amount/), paidOut = find(head, /(paid|money) ?out/, /^debit/, /debit amount/), split = paidIn !== null && paidOut !== null, balance = find(head, /balance/), numeric = (i: number) => i !== date && data.slice(0, 20).every((r) => readAmount(r[i] ?? "") !== null) && data.slice(0, 20).some((r) => readAmount(r[i] ?? ""));
  const amount = split ? null : find(head, /^(transaction )?amount/, /amount|value/) ?? sample.findIndex((_, i) => numeric(i)), text = find(head, /description|details|narrative/, /payee|merchant|counter ?party|name/, /reference|memo/) ?? sample.map((c, i): [number, number] => [i, i === date || numeric(i) ? -1 : c.length]).sort((a, b) => b[1] - a[1])[0]?.[0] ?? 0;
  return { header, order, date, description: [text], amount: amount !== null && amount < 0 ? null : amount, in: split ? paidIn : null, out: split ? paidOut : null, balance, flip: false };
}

/** Turns the file into statement rows. Anything it can't read is reported by line, never skipped in silence. */
export function readStatement(rows: string[][], m: Mapping): { rows: StatementRow[]; problems: string[] } {
  const out: StatementRow[] = [], problems: string[] = [], at = (r: string[], i: number | null) => (i === null ? "" : r[i] ?? "");
  rows.slice(m.header + 1).forEach((r, i) => {
    const n = m.header + 2 + i, cells = m.amount !== null ? [at(r, m.amount)] : [at(r, m.in), at(r, m.out)], when = at(r, m.date); if (!when && !cells.some(Boolean)) return;
    const date = readDate(when, m.order), nums = cells.map(readAmount), balance = m.balance === null || !at(r, m.balance) ? null : readAmount(at(r, m.balance));
    if (!date) { problems.push(`Row ${n}: "${when.slice(0, 30)}" isn't a date in the order chosen.`); return; } if (nums.some((x) => x === null)) { problems.push(`Row ${n}: "${cells.find((_, k) => nums[k] === null)?.slice(0, 30)}" isn't an amount.`); return; } if (m.balance !== null && at(r, m.balance) && balance === null) { problems.push(`Row ${n}: the balance can't be read.`); return; }
    const amount = m.amount !== null ? nums[0]! * (m.flip ? -1 : 1) : nums[0]! - Math.abs(nums[1]!); out.push({ date, description: m.description.map((k) => at(r, k)).filter(Boolean).join(" ").replace(/\s+/g, " ").slice(0, 600), amount: amount || 0, balance });
  });
  return { rows: out, problems };
}

/* ---------- writing ---------- */
export type Cell = string | number | null | undefined;
/** Pence as a plain number for a spreadsheet, such as -1234.50. */
export const pounds = (p: number | null | undefined) => (p === null || p === undefined ? "" : { amount: `${p < 0 ? "-" : ""}${Math.floor(Math.abs(p) / 100)}.${String(Math.abs(p) % 100).padStart(2, "0")}` });
/** A CSV file that Excel opens correctly. Text that a spreadsheet could run as a formula gets a leading apostrophe, so a name like "=HYPERLINK(…)" stays text. */
export function writeCsv(rows: (Cell | { amount: string })[][]): string {
  const cell = (v: Cell | { amount: string }) => { if (v === null || v === undefined) return ""; if (typeof v === "object") return v.amount; const s = typeof v === "string" && /^[\s]*[=+\-@\t\r]/.test(v) ? `'${v}` : String(v); return /[",\r\n]/.test(s) ? `"${s.replaceAll('"', '""')}"` : s; };
  return `\uFEFF${rows.map((r) => r.map(cell).join(",")).join("\r\n")}\r\n`;
}
