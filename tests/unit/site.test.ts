import { readdirSync, readFileSync, statSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { recordEmail } from "@/lib/email-content";
import { plainPath } from "@/lib/log";
import { clientIp, Limiter } from "@/lib/rate-limit";

describe("rate limits", () => {
  it("lets through the limit, then says how long to wait, then starts again", () => { let t = 0; const l = new Limiter(() => t); expect([1, 2, 3].map(() => l.hit("a", 3, 60))).toEqual([0, 0, 0]); t = 15_000; expect(l.hit("a", 3, 60)).toBe(45); expect(l.hit("b", 3, 60)).toBe(0); t = 60_000; expect(l.hit("a", 3, 60)).toBe(0); });
  it("starts again when cleared", () => { const l = new Limiter(() => 0); l.hit("a", 1, 60); l.clear("a"); expect(l.hit("a", 1, 60)).toBe(0); });
  it("never grows without end", () => { const l = new Limiter(() => 0, 100); for (let i = 0; i < 5000; i++) l.hit(`k${i}`, 1, 60); expect((l as unknown as { seen: Map<string, unknown> }).seen.size).toBeLessThanOrEqual(100); });
  it("keeps counting a busy address while a flood of others arrives", () => { let t = 0; const l = new Limiter(() => t, 100); for (let i = 0; i < 50; i++) l.hit(`old${i}`, 1, 1); t = 2000; for (let i = 0; i < 60; i++) l.hit(`new${i}`, 1, 60); expect(l.hit("new0", 1, 60)).toBeGreaterThan(0); });
  it("trusts only the entries our own proxies added", () => { expect(clientIp("6.6.6.6, 1.2.3.4", 1)).toBe("1.2.3.4"); expect(clientIp("6.6.6.6, 1.2.3.4, 10.0.0.1", 2)).toBe("1.2.3.4"); expect(clientIp("1.2.3.4", 3)).toBe("1.2.3.4"); expect(clientIp(null, 1)).toBe("unknown"); });
});
it("logs a path without ids or tokens", () => { expect(plainPath("/c/0f8fad5b-d9cb-469f-a165-70867728950e/invoices")).toBe("/c/:id/invoices"); expect(plainPath(`/x/${"ab".repeat(32)}`)).toBe("/x/:token"); });

describe("emails to customers", () => {
  const line = { description: "Clean <b>all</b>", quantity: "2", unit_price: 5000, discount_bp: 0, account_id: "0f8fad5b-d9cb-469f-a165-70867728950e", vat_code: "standard", vat_name: "Standard 20%", rate_bp: 2000, net: 10000, vat: 2000 }, company = { name: "Bright & Sons", address: "1 Road\nLeeds", vat_number: "GB123456789", payment_details: "Sort 00-00-00" }, r = { number: "INV-0001", date: "2026-12-01", until: "2026-12-31", reference: "PO 9", notes: null, lines: [line], net: 10000, vat: 2000, total: 12000, company, contact: "Pat <script>alert(1)</script>" };
  it("shows the same amounts as the record, and no code from it", () => { const m = recordEmail("invoice", r, ""); for (const x of ["INV-0001", "100.00", "20.00", "£120.00", "31/12/2026", "PO 9", "Sort 00-00-00", "GB123456789"]) { expect(m.html).toContain(x); expect(m.text).toContain(x); } expect(m.html).not.toContain("<script>"); expect(m.html).not.toContain("<b>all"); expect(m.html).toContain("Bright &#38; Sons"); expect(m.subject).toBe("Invoice INV-0001 from Bright & Sons"); });
  it("a reminder asks for what is left, and says late only when it is", () => { const m = recordEmail("reminder", r, "", 4500, true); expect(m.html).toContain("£45.00"); expect(m.html).toContain("It was due on 31/12/2026"); expect(m.html).not.toContain("£120.00"); expect(recordEmail("reminder", r, "", 4500, false).html).not.toContain("It was due"); });
  it("a quote and a credit note don't ask for payment", () => { for (const k of ["quote", "credit_note"] as const) expect(recordEmail(k, r, "").html).not.toContain("How to pay"); expect(recordEmail("quote", r, "").html).toContain("Valid until"); expect(recordEmail("credit_note", r, "").html).not.toContain(">Due<"); });
  it("uses the sender's own words, safely", () => { const m = recordEmail("invoice", r, "Hi\n<img src=x>"); expect(m.html).toContain("Hi<br>&#60;img"); expect(m.html).not.toContain("Thank you for your business"); });
});
it("the email key is never sent to a browser", () => { const files = (d: string): string[] => readdirSync(d).flatMap((f) => (statSync(`${d}/${f}`).isDirectory() ? files(`${d}/${f}`) : [`${d}/${f}`])); for (const f of files("src")) { const s = readFileSync(f, "utf8"); if (/^"use client"/.test(s)) expect(s, f).not.toMatch(/@\/lib\/(env|email|guard)"/); if (/RESEND|TEST_LIMIT/.test(s)) expect(f).toBe("src/lib/env.ts"); } });
