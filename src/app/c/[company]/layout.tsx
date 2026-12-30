import type { ReactNode } from "react";
import { z } from "zod";
import { PageNav } from "@/components/page-nav";
import { SideMenu, TopBar, type Menu } from "@/components/shell";
import { requireCompany } from "@/lib/auth";
import { ROLES } from "@/lib/schemas";

export default async function CompanyLayout({ params, children }: { params: Promise<{ company: string }>; children: ReactNode }) {
  const { company, role, db } = await requireCompany((await params).company, "journals"), all = await db.from("companies").select("id,name").order("name");
  const list = z.array(z.object({ id: z.uuid(), name: z.string() })).parse(all.data ?? []).map((x): [string, string] => [x.id, x.name]);
  const books = role === "owner" || role === "accountant", groups: Menu = [
    ["Sales", [["invoices", "Invoices"], ["quotes", "Quotes"], ["credit-notes", "Credit notes"], ["money-in", "Money in"], ["customers", "Customers"], ["items", "Products and services"]]],
    ["Purchases", [["bills", "Bills"], ["supplier-credits", "Supplier credits"], ["expenses", "Expenses"], ["money-out", "Money out"], ["suppliers", "Suppliers"]]],
    ["Banking", [["bank", "Bank accounts"], ["bank-rules", "Bank rules"]]],
    ["VAT", [["vat/returns", "VAT returns"], ["vat/adjustments", "VAT adjustments"]]],
    ["Accounting", [["journals", "Journals"], ["repeating", "Repeating entries"], ["accounts", "Chart of accounts"], ["periods", "Periods"]]],
    ["Reports", [["reports/profit-and-loss", "Profit and loss"], ["reports/balance-sheet", "Balance sheet"], ["reports/aged-debtors", "Aged debtors"], ["reports/aged-creditors", "Aged creditors"], ["reports/trial-balance", "Trial balance"], ["reports/general-ledger", "General ledger"], ["reports/unused-credits", "Unused credits"], ["reports/checks", "Checks and export"]]],
    ["Company", [...(books ? [["activity", "Activity"] as [string, string]] : []), ["payment-options", "Payment options"], ["users", "Users"], ["settings", "Settings"]]],
  ];
  return <><TopBar companies={list} current={company.id} role={ROLES[role]} /><div className="md:flex"><SideMenu base={`/c/${company.id}`} groups={groups} /><main className="w-full min-w-0 max-w-5xl px-4 py-6 md:px-8 print:max-w-none print:p-0"><PageNav base={`/c/${company.id}`} />{children}</main></div></>;
}
