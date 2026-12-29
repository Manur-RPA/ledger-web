import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { TransferForm } from "@/components/bank-forms";
import { Alert, H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getAccounts } from "@/lib/ledger";

export const metadata: Metadata = { title: "Record transfer" };
export default async function Transfer({ params }: { params: Promise<{ company: string }> }) { const { company, role, db } = await requireCompany((await params).company, "bank/transfer"); if (role === "readonly") notFound(); const banks = (await getAccounts(db, company.id)).filter((a) => a.is_bank && a.is_active); return <><H1>Record transfer</H1><p className="mb-4 max-w-2xl text-soft">Record each transfer once. When both statements are imported, one line from each is matched to it.</p>{banks.length > 1 ? <TransferForm company={company.id} banks={banks} today={today()} /> : <Alert>You need two bank accounts to record a transfer. Add another under Accounts.</Alert>}</>; }
