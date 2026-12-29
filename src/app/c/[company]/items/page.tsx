import type { Metadata } from "next";
import Link from "next/link";
import { Pager } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Bar, Empty, num, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { one, report, type Query } from "@/lib/ledger";
import { formatPence } from "@/lib/money";
import { itemListRow } from "@/lib/schemas";
import { skipOf } from "@/lib/trade";

export const metadata: Metadata = { title: "Products and services" };
const SIZE = 50;
export default async function Items({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "items"), q = await searchParams, search = one(q.q).slice(0, 100), skip = skipOf(q.skip), all = await report(db, "list_items", { p_company: c.id, p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }, itemListRow), rows = all.slice(0, SIZE), books = role === "owner" || role === "accountant", base = `/c/${c.id}/items`;
  return <><Bar title="Products and services">{books && <><Button asChild variant="outline"><Link href={`${base}/import`}>Import</Link></Button><Button asChild><Link href={`${base}/new`}>New product or service</Link></Button></>}</Bar><form className="mb-4 flex flex-wrap items-end gap-3"><Input label="Search name, code, description or account" name="q" defaultValue={search} /><Button variant="outline">Search</Button></form>
    {rows.length ? <Table head={["Name", "Code", "Description", ">Price", "Sales account", "Purchase account"]}>{rows.map((r) => <tr key={r.id}><td><Link className="text-brand underline" href={`${base}/${r.id}`}>{r.name}</Link> {!r.is_active && <Tag tone="bad">Off</Tag>}</td><td>{r.code}</td><td>{r.sales_description ?? r.purchase_description}</td><td className={num}>{r.sales_price === null ? "" : formatPence(r.sales_price)}</td><td>{r.sales_account}</td><td>{r.purchase_account}</td></tr>)}</Table> : <Empty>{search ? "Nothing matches." : "No products or services yet. They fill in the lines of invoices and bills for you."}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search }} /></>;
}
