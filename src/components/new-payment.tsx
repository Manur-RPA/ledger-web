import Link from "next/link";
import { notFound } from "next/navigation";
import { AutoSelect } from "@/components/ledger-forms";
import { PaymentForm } from "@/components/trade-forms";
import { Button } from "@/components/ui/button";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getMethods } from "@/lib/lists";
import { getAccounts, one, type Query } from "@/lib/ledger";
import type { Side } from "@/lib/schemas";
import { chooseContacts, openItems } from "@/lib/trade";

export async function NewPayment({ params, searchParams, side }: { params: Promise<{ company: string }>; searchParams: Query; side: Side }) {
  const sale = side === "sales", { company: c, role, db } = await requireCompany((await params).company, sale ? "money-in/new" : "money-out/new"); if (role === "readonly") notFound();
  const q = await searchParams, contacts = await chooseContacts(db, c.id, side, one(q.contact)), who = contacts.find((x) => x.id === one(q.contact)), [items, accounts] = await Promise.all([who ? openItems(db, c.id, who.id) : [], getAccounts(db, c.id)]), methods = who ? await getMethods(db, c.id) : [];
  return <><H1>{sale ? "Payment from a customer" : "Payment to a supplier"}</H1><form className="mb-5 max-w-sm"><AutoSelect label={sale ? "Customer" : "Supplier"} name="contact" value={who?.id ?? ""} options={[["", "Choose"], ...contacts.map((x): [string, string] => [x.id, x.name])]} /><noscript><Button variant="outline">Show</Button></noscript></form>
    {who ? <PaymentForm key={who.id} company={c.id} side={side} contact={who.id} items={items.filter((x) => x.side === side && (x.type === "invoice" || x.type === "bill"))} banks={accounts.filter((a) => a.is_bank && a.is_active)} methods={methods} today={today()} picked={one(q.document)} /> : <p className="text-soft">{contacts.length ? "Choose who the payment is with to see what is unpaid." : <Link className="text-brand underline" href={`/c/${c.id}/contacts/new?side=${side}`}>Add a {sale ? "customer" : "supplier"} first</Link>}</p>}</>;
}
