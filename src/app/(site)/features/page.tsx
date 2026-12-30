import type { Metadata } from "next";
import { Lead } from "@/components/site";
import { Tick } from "@/components/ui/misc";

export const metadata: Metadata = { title: "Features", description: "Everything the app does today, and what it doesn't do yet." };
const ALL: [string, string, string[]][] = [
  ["Sales", "From the first quote to the money arriving.", ["Quotes that become invoices in one step", "Invoices and credit notes, with your payment terms", "Email invoices, quotes and reminders", "Part payments, advances, refunds and write-offs", "Customer statements, with amounts owed by age", "Credit limits"]],
  ["Purchases", "Know what you owe, and when.", ["Bills, expenses and supplier credits", "Receipts and files kept with each record", "A warning when a supplier's invoice number comes up twice", "Payments split across several bills"]],
  ["Bank", "Your books agree with your bank, and you can prove it.", ["CSV statement import that spots repeated lines", "Suggested matches for payments and bills", "Rules that sort routine lines", "Transfers between accounts", "Reconciliation that must agree to the penny"]],
  ["VAT", "Worked out as you go, and open to inspection.", ["The nine-box return for standard VAT accounting", "Every box opens to show its entries", "Adjustments with a reason", "A check on bills unpaid after six months", "Months locked once a return is approved"]],
  ["Accounting", "For the person who has to sign it off.", ["Double-entry journals, with drafts and approval", "Journals that repeat, or reverse themselves", "Profit and loss, balance sheet, trial balance and general ledger", "A comparison with an earlier period", "Opening balances from your old system", "CSV downloads and print to PDF"]],
  ["People", "Everyone sees what they need, and no more.", ["Owner, accountant, bookkeeper and read-only access", "Approval limits", "A log of who did what, and when", "Several companies under one login"]],
];
export default function Features() { return <><Lead title="Everything it does today"><p>No add-ons, and nothing on this list is a promise for later.</p></Lead>
  <div className="mx-auto grid max-w-6xl gap-5 px-5">{ALL.map(([h, t, l]) => <section key={h} className="reveal card grid gap-x-12 gap-y-5 rounded-[28px] p-7 sm:p-9 md:grid-cols-[260px_1fr]"><div><h2 className="text-2xl font-bold">{h}</h2><p className="mt-1 text-soft">{t}</p></div><ul className="grid content-start gap-x-10 gap-y-2.5 sm:grid-cols-2">{l.map((x) => <li key={x} className="flex gap-3"><Tick className="mt-0.5 text-brand" />{x}</li>)}</ul></section>)}
    <section className="reveal grid gap-x-12 gap-y-5 rounded-[28px] border border-dashed border-line p-7 sm:p-9 md:grid-cols-[260px_1fr]"><div><h2 className="text-2xl font-bold">Not yet</h2><p className="mt-1 text-soft">So there are no surprises.</p></div><ul className="grid content-start gap-x-10 gap-y-2.5 text-soft sm:grid-cols-2">{["Sending VAT returns to HMRC", "Live bank feeds", "Flat rate, cash accounting and margin schemes", "Reverse charge, imports and partial exemption", "Payroll", "Stock", "Foreign currency", "Card payments on invoices"].map((x) => <li key={x}>{x}</li>)}</ul></section></div></>; }
