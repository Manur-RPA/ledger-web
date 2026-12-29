import { describe, expect, it } from "vitest";
import { readAccounts, readItems } from "@/lib/quickbooks";
import { refuse, sizeText, typeOf } from "@/lib/upload";

const HEAD = "Account number,Account name,Account type,Detail type,Description,Currency\n", one = (row: string) => readAccounts(HEAD + row).rows[0];
describe("a QuickBooks chart of accounts", () => {
  it.each([[",Till,Cash at bank and in hand,Current,,GBP", "current_asset", true], [",Visa,Credit Card,Credit Card,,GBP", "current_liability", true], [",Van,Tangible assets,Other Tangible Assets,,GBP", "fixed_asset", false], [",PAYE,Current liabilities,Current Liabilities,,GBP", "current_liability", false], [",Shares,Equity,Share capital,,GBP", "equity", false], [",Fees,Income,Sales,,GBP", "income", false], [",Grant,Other Income,Other,,GBP", "other_income", false], [",Food,Cost of sales,Other,,GBP", "cost_of_sales", false], [",Rent,Expenses,Rent,,GBP", "operating_expense", false], [",Tax,Other Expense,Other,,GBP", "other_expense", false], [",Loan,Non-current liabilities,Loan,,GBP", "long_term_liability", false]])("%s", (row, subtype, bank) => expect(one(row)).toMatchObject({ subtype, is_bank: bank }));
  it("keeps the code and the place under its parent", () => expect(one('2450,"Money held : P/M  Ann Example",Current liabilities,Current Liabilities,,GBP')).toEqual({ path: "Money held:P/M Ann Example", code: "2450", subtype: "current_liability", is_bank: false }));
  it.each([["1100,Trade Debtors,Debtors,Debtors,,GBP", "trade_debtors"], ["2000,Trade Creditors,Creditors,Creditors,,GBP", "trade_creditors"], [",Taxes:VAT Liability,Current liabilities,Current Liabilities,,GBP", "vat_control"], [",Retained Earnings,Equity,Retained Earnings,,GBP", "retained_earnings"], [",Costs:Bad debts,Expenses,Other,,GBP", "bad_debts"], [",Trade Debtors (old),Current assets,Other,,GBP", undefined], [",Another supplier,Creditors,Creditors,,GBP", undefined]])("%s", (row, want) => expect(one(row)?.system).toBe(want));
  it("leaves out accounts only QuickBooks needs", () => expect(readAccounts(HEAD + ",Unapplied Cash Payment,Income,Unapplied Cash Payment Income,,GBP\n,Sales,Income,Sales,,GBP")).toMatchObject({ skipped: ["Unapplied Cash Payment"], rows: [{ path: "Sales" }] }));
  it("reports a type it doesn't know instead of guessing", () => expect(one(",Odd,Mystery,,,GBP")?.subtype).toBe(""));
  it.each(["", "Date,Amount\n1/1/2025,5", "hello"])("refuses another kind of file: %j", (t) => expect(readAccounts(t).problem).toBeTruthy());
});
describe("a QuickBooks products and services list", () => {
  const H = "Product/Service Name,Quantity on hand,Item type,Category,Item/Service code,Price,Cost,Income Account,Expense Account,Stock asset account,Sales Description,Purchase Description,Reorder Point,Preferred Supplier\n";
  it("reads every column we keep", () => expect(readItems(H + 'Room 1,0,Service,,Weeks,"1,250.50",30,Income:Long Term,Costs,,Fees,Bought in,,').rows).toEqual([{ name: "Room 1", code: "Weeks", sales_description: "Fees", purchase_description: "Bought in", sales_price: 125050, purchase_price: 3000, sales_account: "Income:Long Term", purchase_account: "Costs" }]));
  it("an empty price stays empty", () => expect(readItems(H + "Hours,0,Service,,,,,Sales,,,,,,").rows[0]).toMatchObject({ sales_price: null, purchase_price: null })); it("refuses a chart of accounts", () => expect(readItems(HEAD).problem).toBeTruthy());
});
describe("files to attach", () => {
  it.each([["Bill.PDF", "application/pdf"], ["photo.jpeg", "image/jpeg"], ["a.b.csv", "text/csv"], ["run.exe", undefined], ["page.html", undefined], ["pic.svg", undefined], ["noname", undefined]])("%s", (n, t) => expect(typeOf(n)).toBe(t));
  it("says why a file is refused", () => { expect(refuse({ name: "a.pdf", size: 10 * 1024 * 1024 })).toBeNull(); expect(refuse({ name: "a.pdf", size: 10 * 1024 * 1024 + 1 })).toContain("10 MB"); expect(refuse({ name: "a.pdf", size: 0 })).toContain("empty"); expect(refuse({ name: "a.exe", size: 5 })).toContain("can't be attached"); }); it("shows sizes", () => expect([500, 2048, 1572864].map(sizeText)).toEqual(["500 bytes", "2 KB", "1.5 MB"]));
});
