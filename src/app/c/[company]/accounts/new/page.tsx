import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AccountForm } from "@/components/ledger-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts } from "@/lib/ledger";

export const metadata: Metadata = { title: "Add account" };
export default async function NewAccount({ params }: { params: Promise<{ company: string }> }) { const { company, role, db } = await requireCompany((await params).company, "accounts/new"); if (role !== "owner" && role !== "accountant") notFound(); return <><H1>Add account</H1><AccountForm company={company.id} accounts={await getAccounts(db, company.id)} /></>; }
