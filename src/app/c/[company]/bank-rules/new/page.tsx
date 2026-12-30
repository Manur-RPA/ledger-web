import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { RuleForm, type RuleStart } from "@/components/rule-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts, report, type Query } from "@/lib/ledger";
import { vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "New bank rule" };
export default async function NewRule({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "bank-rules/new"); if (role !== "owner" && role !== "accountant") notFound(); const from = z.uuid().safeParse((await searchParams).line); let start: RuleStart | undefined;
  if (from.success) { const [{ data }, last] = await Promise.all([db.from("bank_lines").select("account_id,description,amount").eq("company_id", c.id).eq("id", from.data).maybeSingle(), report(db, "last_bank_coding", { p_company: c.id, p_line: from.data }, z.object({ account_id: z.uuid(), vat_code: z.string() }))]); if (data) start = { match_text: String(data.description).replace(/[\d/*#-]{3,}.*$/, "").trim().slice(0, 100) || String(data.description).slice(0, 100), direction: Number(data.amount) > 0 ? "in" : "out", bank: String(data.account_id), account: last[0]?.account_id, vat: last[0]?.vat_code }; }
  const [accounts, vat] = await Promise.all([getAccounts(db, c.id), vatCodes(db, c.id)]); return <><H1>New bank rule</H1><RuleForm company={c.id} start={start} accounts={accounts} vat={vat} /></>;
}
