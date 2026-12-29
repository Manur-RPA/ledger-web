import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ImportForm } from "@/components/bank-forms";
import { H1 } from "@/components/ui/misc";
import { requireBank } from "@/lib/bank";
import { ukDate } from "@/lib/format";

export const metadata: Metadata = { title: "Import statement" };
export default async function Import({ params }: { params: Promise<{ company: string; account: string }> }) { const { company, bank, edits } = await requireBank(await params, "/import"); if (!edits) notFound(); return <><H1>Import into {bank.name}</H1><p className="mb-4 max-w-2xl text-soft">Export your statement from your bank as CSV. The file isn&apos;t stored, only the dates, descriptions, amounts and balances you choose.{bank.statement_date && ` The last statement here ends on ${ukDate(bank.statement_date)}.`}</p><ImportForm company={company.id} account={bank.id} /></>; }
