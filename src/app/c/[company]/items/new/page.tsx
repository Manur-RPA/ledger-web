import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ItemForm } from "@/components/list-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts } from "@/lib/ledger";
import { vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "New product or service" };
export default async function NewItem({ params }: { params: Promise<{ company: string }> }) { const { company: c, role, db } = await requireCompany((await params).company, "items/new"); if (role !== "owner" && role !== "accountant") notFound(); const [accounts, vat] = await Promise.all([getAccounts(db, c.id), vatCodes(db, c.id)]); return <><H1>New product or service</H1><ItemForm company={c.id} accounts={accounts} vat={vat} /></>; }
