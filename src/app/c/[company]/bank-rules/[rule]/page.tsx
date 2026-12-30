import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { RuleForm } from "@/components/rule-forms";
import { Button } from "@/components/ui/button";
import { Bar } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getAccounts, report } from "@/lib/ledger";
import { bankRuleRow } from "@/lib/schemas";
import { vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "Bank rule" };
export default async function RulePage({ params }: { params: Promise<{ company: string; rule: string }> }) {
  const p = await params, { company: c, role, db } = await requireCompany(p.company, `bank-rules/${p.rule}`); if (role !== "owner" && role !== "accountant") notFound();
  const [rules, accounts, vat] = await Promise.all([report(db, "list_bank_rules", { p_company: c.id }, bankRuleRow), getAccounts(db, c.id), vatCodes(db, c.id)]), rule = rules.find((r) => r.id === p.rule); if (!rule) notFound();
  return <><Bar title={rule.name}><Button asChild variant="outline"><Link href={`/c/${c.id}/bank-rules`}>All rules</Link></Button></Bar><RuleForm key={rule.version} company={c.id} rule={rule} accounts={accounts} vat={vat} /></>;
}
