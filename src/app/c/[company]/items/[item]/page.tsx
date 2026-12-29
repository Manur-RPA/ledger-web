import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { ItemForm } from "@/components/list-forms";
import { RecordNav } from "@/components/record-nav";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { ITEM_COLUMNS, itemRow } from "@/lib/schemas";
import { vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "Product or service" };
export default async function ItemPage({ params }: { params: Promise<{ company: string; item: string }> }) {
  const p = await params, { company: c, role, db } = await requireCompany(p.company, `items/${p.item}`); if (!z.uuid().safeParse(p.item).success) notFound(); const { data, error } = await db.from("items").select(ITEM_COLUMNS).eq("company_id", c.id).eq("id", p.item).maybeSingle(); if (error) throw new Error("The product or service could not be loaded."); if (!data) notFound();
  const i = itemRow.parse(data), [accounts, vat] = await Promise.all([getAccounts(db, c.id), vatCodes(db, c.id)]), account = (x: string | null) => { const a = accounts.find((y) => y.id === x); return a ? `${a.code} ${a.name}` : null; };
  const facts: [string, string | null][] = [["Code", i.code], ["Sales description", i.sales_description], ["Price", i.sales_price === null ? null : formatPence(i.sales_price)], ["Sales account", account(i.sales_account_id)], ["Purchase description", i.purchase_description], ["Cost", i.purchase_price === null ? null : formatPence(i.purchase_price)], ["Purchase account", account(i.purchase_account_id)]];
  return <><RecordNav db={db} company={c.id} kind="item" id={i.id} list="items" all="All products and services" /><H1>{i.name}</H1>{role === "owner" || role === "accountant" ? <ItemForm company={c.id} item={i} accounts={accounts} vat={vat} /> : <dl className="grid gap-3 sm:grid-cols-3">{facts.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt className="text-sm text-soft">{k}</dt><dd>{v}</dd></div>)}</dl>}</>;
}
