import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ImportForm } from "@/components/list-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";

export const metadata: Metadata = { title: "Import accounts" };
export default async function ImportAccounts({ params }: { params: Promise<{ company: string }> }) { const { company: c, role } = await requireCompany((await params).company, "accounts/import"); if (role !== "owner" && role !== "accountant") notFound(); return <><H1>Import a chart of accounts</H1><p className="mb-4 max-w-2xl text-soft">Accounts already here don&apos;t change. New ones keep their place under their parent, and get a number if they have none. Balances aren&apos;t imported: enter them as opening balances. Nothing is saved until you press Import.</p><ImportForm company={c.id} kind="accounts" /></>; }
