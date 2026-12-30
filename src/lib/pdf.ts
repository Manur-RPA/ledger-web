import "server-only";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import PDFDocument from "pdfkit";
import { formatPence, formatPercent, money } from "@/lib/money";
import { rates, type Sheet } from "@/lib/paper";

/** Some letters aren't in our font. Better no PDF than an invoice with boxes where the name should be. */
export class NoLetters extends Error {}
let fonts: { plain: Buffer; bold: Buffer } | undefined;
const load = () => (fonts ??= { plain: readFileSync(join(process.cwd(), "src/fonts/IBMPlexSans-Regular.woff")), bold: readFileSync(join(process.cwd(), "src/fonts/IBMPlexSans-SemiBold.woff")) });
const INK = "#171b26", SOFT = "#5a6275", LINE = "#d9dde6", LEFT = 48, RIGHT = 547, WIDE = RIGHT - LEFT, FOOT = 780;
type Col = { head: string; width: number; right?: boolean; of: (l: Sheet["d"]["lines"][number]) => string };

/** The same page as the screen, as an A4 PDF. */
export async function sheetPdf(s: Sheet): Promise<Buffer> {
  const { plain, bold } = load(), doc = new PDFDocument({ size: "A4", margins: { top: 48, left: LEFT, right: 595.28 - RIGHT, bottom: 0 }, bufferPages: true, lang: "en-GB", displayTitle: true, info: { Title: `${s.title} ${s.number}`, Author: s.company.name } }), parts: Buffer[] = [];
  const done = new Promise<Buffer>((ok, bad) => { doc.on("data", (x: Buffer) => parts.push(x)); doc.on("end", () => ok(Buffer.concat(parts))); doc.on("error", bad); });
  doc.registerFont("plain", plain); doc.registerFont("bold", bold); doc.font("plain");
  const face = (doc as unknown as { _font: { font: { hasGlyphForCodePoint: (n: number) => boolean } } })._font.font;
  const clean = (v: string) => { const t = v.replace(/\r\n?/g, "\n").replace(/\t/g, " ").replace(/[\u00a0\u202f]/g, " "); for (const c of t) if (c !== "\n" && !face.hasGlyphForCodePoint(c.codePointAt(0)!)) throw new NoLetters(c); return t; };
  type Look = { size?: number; bold?: boolean; color?: string; width?: number; right?: boolean };
  const set = (o: Look) => doc.font(o.bold ? "bold" : "plain").fontSize(o.size ?? 9.5).fillColor(o.color ?? INK), high = (v: string, o: Look) => set(o).heightOfString(clean(v), { width: o.width ?? WIDE, lineGap: 1.5 });
  /** Writes in a box and returns where it ends. Nothing moves to a new page by itself. */
  const put = (v: string, x: number, y: number, o: Look = {}) => { const h = high(v, o); set(o).text(clean(v), x, y, { width: o.width ?? WIDE, align: o.right ? "right" : "left", lineGap: 1.5 }); return y + h; };
  const rule = (y: number, x = LEFT, to = RIGHT, color = LINE, w = 0.7) => doc.moveTo(x, y).lineTo(to, y).lineWidth(w).strokeColor(color).stroke();
  const party = (p: Sheet["company"] | null | undefined) => [p?.address, p?.email, p?.vat_number && `VAT number ${p.vat_number}`].filter(Boolean).join("\n");
  const room = (y: number, need: number) => { if (y + need <= FOOT) return y; doc.addPage(); return 48; };

  const vat = !!s.company.vat_number, off = s.d.lines.some((l) => l.discount_bp); let y = 48;
  if (s.stamp) y = put(s.stamp, LEFT, y, { size: 18, bold: true, color: "#a81e1e" }) + 6;
  let a = put(s.title, LEFT, y, { size: 20, bold: true, width: 270 }) + 8; for (const [k, v] of s.facts) if (v) { const end = put(v, LEFT + 92, a, { width: 190 }); put(k, LEFT, a, { color: SOFT, width: 88 }); a = end + 1; }
  let b = put(s.company.name, 345, y + 4, { size: 11, bold: true, width: RIGHT - 345 }) + 1; const from = party(s.company); if (from) b = put(from, 345, b, { width: RIGHT - 345 });
  y = Math.max(a, b) + 22; a = put(s.to, LEFT, y, { color: SOFT, size: 9 }) + 1; a = put(s.contact?.name ?? "", LEFT, a, { bold: true, width: 240 }); const { address, vat_number } = s.contact ?? {}, whom = party({ name: "", address, vat_number }); if (whom) a = put(whom, LEFT, a + 1, { width: 240 });
  if (s.d.delivery_address) { b = put("Deliver to", 345, y, { color: SOFT, size: 9 }) + 1; a = Math.max(a, put(s.d.delivery_address, 345, b, { width: RIGHT - 345 })); } y = a + 24;

  const cols: Col[] = [{ head: "Quantity", width: 52, right: true, of: (l) => l.quantity }, { head: "Price", width: 66, right: true, of: (l) => formatPence(l.unit_price) }, ...(off ? [{ head: "Discount", width: 52, right: true, of: (l) => (l.discount_bp ? `${formatPercent(l.discount_bp)}%` : "") } as Col] : []), ...(vat ? [{ head: "VAT rate", width: 90, of: (l) => l.vat_name } as Col] : []), { head: vat ? "Before VAT" : "Amount", width: 78, right: true, of: (l) => formatPence(l.net) }], text = WIDE - cols.reduce((t, c) => t + c.width, 0) - 8;
  const gap = (c: Col) => (c.right ? 6 : 14), heads = (at: number) => { const o: Look = { size: 8.5, color: SOFT }; put("Description", LEFT, at, { ...o, width: text }); let x = LEFT + text + 8; for (const c of cols) { put(c.head, x + gap(c), at, { ...o, width: c.width - gap(c), right: c.right }); x += c.width; } rule(at + 15); return at + 21; };
  y = heads(room(y, 60));
  for (const l of s.d.lines) {
    const h = Math.max(high(l.description, { width: text }), ...cols.map((c) => high(c.of(l), { width: c.width - gap(c) }))); if (y + h > FOOT) { doc.addPage(); y = heads(48); }
    put(l.description, LEFT, y, { width: text }); let x = LEFT + text + 8; for (const c of cols) { put(c.of(l), x + gap(c), y, { width: c.width - gap(c), right: c.right }); x += c.width; } y += h + 5; rule(y); y += 6;
  }
  const notes = [s.d.discount_bp > 0 && `Amounts are after a ${formatPercent(s.d.discount_bp)}% discount.`, s.d.includes_vat && vat && "Prices include VAT."].filter(Boolean).join(" "); if (notes) y = put(notes, LEFT, room(y, 20), { size: 8.5, color: SOFT }) + 4;

  const table = vat ? rates(s.d.lines) : []; y = room(y + 10, Math.max(70, 18 + table.length * 15)); const top = y;
  if (vat) { let r = y; const row = (n: string, p: string, q: string, o: Look) => { put(n, LEFT, r, { ...o, width: 110 }); put(p, LEFT + 110, r, { ...o, width: 70, right: true }); put(q, LEFT + 185, r, { ...o, width: 60, right: true }); r += 15; }; row("VAT rate", "Before VAT", "VAT", { size: 8.5, color: SOFT }); for (const t of table) row(t.name, formatPence(t.net), formatPence(t.vat), { size: 9 }); y = r; }
  let t = top; const sum = (k: string, v: number, o: Look = {}) => { put(k, 345, t, { ...o, width: 110 }); put(money(v), 445, t, { ...o, width: RIGHT - 445, right: true }); }; if (vat) { sum("Total before VAT", s.d.net); t += 16; sum("Total VAT", s.d.vat); t += 18; }
  rule(t, 345, RIGHT, INK, 0.8); t += 6; sum(s.total, s.d.total, { bold: true, size: 12 }); t += 20; rule(t, 345, RIGHT, INK, 0.8); rule(t + 2.5, 345, RIGHT, INK, 0.8); y = Math.max(y, t + 4) + 20;
  if (s.pay) { y = room(y, high(s.pay, { width: 380 }) + 16); y = put("How to pay", LEFT, y, { size: 9, color: SOFT }) + 1; y = put(s.pay, LEFT, y, { width: 380 }) + 16; }
  if (s.d.notes) { y = room(y, Math.min(700, high(s.d.notes, { width: 420 }))); y = put(s.d.notes, LEFT, y, { width: 420 }) + 12; }
  if (s.small) put(s.small, LEFT, room(y, 16), { size: 8.5, color: SOFT });
  const { count } = doc.bufferedPageRange(); for (let i = 0; i < count; i++) { doc.switchToPage(i); put(`${s.company.name}, ${s.title.toLowerCase().replace("vat", "VAT")} ${s.number}`, LEFT, 804, { size: 8, color: SOFT, width: 380 }); put(`Page ${i + 1} of ${count}`, 447, 804, { size: 8, color: SOFT, width: 100, right: true }); }
  doc.end(); return done;
}
/** Sends a PDF to the browser, or a plain reason why there isn't one. */
export async function pdfResponse(s: Sheet, name: string): Promise<Response> {
  try { return new Response(new Uint8Array(await sheetPdf(s)), { headers: { "content-type": "application/pdf", "content-disposition": `attachment; filename="${name}"`, "cache-control": "private, no-store" } }); }
  catch (e) { if (!(e instanceof NoLetters)) throw e; return new Response(`This PDF can't be made, because our font doesn't have the letter “${e.message}”. Go back, press Print, and choose Save as PDF instead.`, { status: 422, headers: { "content-type": "text/plain; charset=utf-8" } }); }
}
