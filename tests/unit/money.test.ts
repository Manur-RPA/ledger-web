import { describe, expect, it } from "vitest";
import { formatPence, money, parsePence } from "@/lib/money";
import { dateSchema } from "@/lib/schemas";

describe("money", () => {
  it.each([["1,234.50", 123450], ["£1 234.5", 123450], [".5", 50], ["0", 0], ["1.", null], ["19.99", 1999], ["1.10", 110], ["999,999,999.99", 99_999_999_999], ["1,000,000,000", null], ["-5", null], ["(5)", null], ["1.999", null], ["12,34", null], ["1e3", null], ["abc", null], ["", null], [".", null], ["١٢", null]])("reads %s", (t, p) => expect(parsePence(t)).toBe(p));
  it("reads back everything it shows", () => { for (let i = 0; i < 20_000; i++) { const p = i < 1000 ? i : Math.floor(Math.random() * 99_999_999_999); expect(parsePence(formatPence(p))).toBe(p); } });
  it("shows negatives", () => { expect(formatPence(-5)).toBe("-0.05"); expect(money(-123456)).toBe("-£1,234.56"); });
  it.each([["2024-02-29", true], ["2025-02-29", false], ["2025-13-01", false], ["28/12/2026", false], ["", false]])("date %s", (d, ok) => expect(dateSchema.safeParse(d).success).toBe(ok));
});
