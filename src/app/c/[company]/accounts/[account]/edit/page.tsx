import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AccountForm } from "@/components/ledger-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts } from "@/lib/ledger";

export const metadata: Metadata = { title: "Edit account" };
export default async function EditAccount({ params }: { params: Promise<{ company: string; account: string }> }) { const p = await params, { company, role, db } = await requireCompany(p.company, `accounts/${p.account}/edit`); if (role !== "owner" && role !== "accountant") notFound(); const accounts = await getAccounts(db, company.id), a = accounts.find((x) => x.id === p.account); if (!a) notFound(); return <><H1>Edit {a.name}</H1><AccountForm company={company.id} account={a} accounts={accounts} /></>; }
