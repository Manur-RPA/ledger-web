import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { BringInForm } from "@/components/import-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { one, type Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "Import customers or suppliers" };
export default async function Page({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const kind = one((await searchParams).side) === "purchases" ? "suppliers" : "customers", { company: c, role } = await requireCompany((await params).company, `contacts/import?side=${kind === "suppliers" ? "purchases" : "sales"}`); if (role !== "owner" && role !== "accountant") notFound();
  return <><H1>Import {kind}</H1><p className="mb-4 max-w-2xl text-soft">You see what will happen to each row first. Nothing is saved until you press Import. Balances in the file aren&apos;t used: enter unpaid {kind === "customers" ? "invoices" : "bills"} under <Link className="text-brand underline" href={`/c/${c.id}/journals/opening`}>Opening balances</Link>.</p><BringInForm key={kind} company={c.id} kind={kind} /></>;
}
