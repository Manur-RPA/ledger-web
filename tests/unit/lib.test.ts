import { describe, expect, it, vi } from "vitest";
import { dbFailure } from "@/lib/errors";
import { actionName, changes } from "@/lib/format";
import { safePath } from "@/lib/paths";
import { codeSchema, companySchema, emailSchema, passwordSchema } from "@/lib/schemas";

describe("safePath", () => {
  it.each(["/companies", "/c/1/users?before=5", "/invite"])("allows %s", (p) => expect(safePath(p)).toBe(p));
  it.each(["https://evil.test", "//evil.test", "/\\evil.test", "/\t/evil.test", "javascript:alert(1)", "", null, undefined, ["/a"], "/..//evil.test"])("refuses %s", (p) => expect(safePath(p)).toBe("/companies"));
});
describe("company form", () => {
  const base = { name: " Acme ", address: "", email: "", vatRegistered: "on", vatNumber: "gb 123 456 789", vatFeatures: ["flat_rate"], yearStart: "4-6" };
  it("tidies input", () => expect(companySchema.parse(base)).toEqual({ name: "Acme", address: null, email: null, vatRegistered: true, vatNumber: "GB123456789", vatFeatures: ["flat_rate"], month: 4, day: 6 }));
  it("drops VAT details when not registered", () => expect(companySchema.parse({ ...base, vatRegistered: null })).toMatchObject({ vatRegistered: false, vatNumber: null, vatFeatures: [] }));
  it.each([{ name: " " }, { name: "x".repeat(121) }, { vatNumber: "123" }, { vatFeatures: ["magic"] }, { yearStart: "2-30" }, { email: "nope" }])("refuses %o", (x) => expect(companySchema.safeParse({ ...base, ...x }).success).toBe(false));
});
describe("login fields", () => {
  it("tidies", () => { expect(emailSchema.parse(" A@B.test ")).toBe("a@b.test"); expect(codeSchema.parse("123 456")).toBe("123456"); });
  it("refuses", () => { expect(passwordSchema.safeParse("short").success).toBe(false); expect(passwordSchema.safeParse("x".repeat(73)).success).toBe(false); expect(codeSchema.safeParse("12345a").success).toBe(false); });
});
describe("errors", () => {
  it("shows our own refusals", () => expect(dbFailure({ code: "P0001", message: "Your role does not allow this." })).toEqual({ ok: false, error: "Your role does not allow this." }));
  it("hides database text from the user and the log", () => { const log = vi.spyOn(console, "error").mockImplementation(() => {}); const r = dbFailure({ code: "23505", message: 'duplicate key (email)=(secret@a.test) in "invitations"', details: "secret" }); expect(JSON.stringify([r, log.mock.calls])).not.toMatch(/secret|duplicate|invitations/); expect(log.mock.calls[0]?.[0]).toContain("23505"); log.mockRestore(); });
});
describe("activity wording", () => {
  it("shows old and new values", () => expect(changes({ old_values: { role: "bookkeeper", user_id: "x" }, new_values: { role: "readonly", user_id: "x" } })).toEqual(["Role: Bookkeeper → Read-only"]));
  it("names every action the database can record", () => { expect(actionName({ action: "remove_member" })).toBe("Removed access"); expect(actionName({ action: "direct_update" })).toBe("Changed outside the app"); });
});
