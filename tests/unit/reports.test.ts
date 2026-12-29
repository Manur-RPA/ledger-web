import { describe, expect, it, vi } from "vitest";
import { z } from "zod";
import { addDays, addMonths, earlier } from "@/lib/compare";
import { parseCsv, pounds, writeCsv } from "@/lib/csv";
import { report, type Db } from "@/lib/ledger";

describe("comparison dates", () => {
  it.each([["2025-03-31", -1, "2025-02-28"], ["2024-03-31", -1, "2024-02-29"], ["2025-02-28", 1, "2025-03-31"], ["2025-01-30", 1, "2025-02-28"], ["2025-01-15", -1, "2024-12-15"], ["2024-02-29", -12, "2023-02-28"], ["2023-02-28", 12, "2024-02-29"], ["2025-11-01", 3, "2026-02-01"]])("%s moved %i months is %s", (d, n, want) => expect(addMonths(d, n)).toBe(want));
  it("steps over a change of clocks", () => expect(addDays("2025-03-30", 1)).toBe("2025-03-31"));
  it("a quarter goes back a quarter", () => expect(earlier("2025-04-01", "2025-06-30", "period")).toEqual({ from: "2025-01-01", to: "2025-03-31" }));
  it("a year goes back a year", () => expect(earlier("2024-04-01", "2025-03-31", "period")).toEqual({ from: "2023-04-01", to: "2024-03-31" }));
  it("part of a month goes back by days", () => expect(earlier("2025-05-11", "2025-05-20", "period")).toEqual({ from: "2025-05-01", to: "2025-05-10" }));
  it("the same dates last year", () => expect(earlier("2025-02-01", "2025-02-28", "year")).toEqual({ from: "2024-02-01", to: "2024-02-29" }));
  it("nothing", () => expect(earlier("2025-02-01", "2025-02-28", "none")).toBeNull());
});
describe("CSV files", () => {
  it("writes pence as pounds", () => expect([0, 5, -5, 123456, -123450].map((p) => writeCsv([[pounds(p)]]).trim().replace("\uFEFF", ""))).toEqual(["0.00", "0.05", "-0.05", "1234.56", "-1234.50"]));
  it("reads back what it wrote", () => expect(parseCsv(writeCsv([["Name", "Note"], ['Smith, "Bob"', "two\nlines"], ["Zoë £5", null]]))).toEqual([["Name", "Note"], ['Smith, "Bob"', "two\nlines"], ["Zoë £5", ""]]));
  it.each(["=1+1", "+44 1234", "-cmd", "@SUM(A1)", "\t=1", " =1"])("a spreadsheet can't run %j", (v) => expect(parseCsv(writeCsv([["x"], [v]]))[1]![0]).toBe(`'${v}`));
  it("numbers stay numbers", () => expect(writeCsv([[-5, pounds(-100)]])).toBe("\uFEFF-5,-1.00\r\n"));
});
describe("long reports", () => {
  const fake = (total: number) => { const range = vi.fn((a: number, b: number) => part(a, b)), part = (a: number, b: number) => ({ data: Array.from({ length: Math.max(0, Math.min(total, b + 1) - a) }, (_, i) => a + i), error: null }); return { range, db: { schema: () => ({ rpc: () => ({ ...part(0, 999), range, then: undefined }) }) } as unknown as Db }; };
  it.each([[0, 0], [999, 0], [1000, 1], [2500, 2]])("%i rows arrive complete", async (n, more) => { const { db, range } = fake(n); expect(await report(db, "x", {}, z.number())).toEqual(Array.from({ length: n }, (_, i) => i)); expect(range).toHaveBeenCalledTimes(more); });
});
