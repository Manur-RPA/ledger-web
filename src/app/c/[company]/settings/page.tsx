import type { Metadata } from "next";
import { ApprovalLimitForm, DocumentLimitForm, SettingsForm } from "@/components/company-forms";
import { H1, H2 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { VAT_FEATURES, YEAR_STARTS } from "@/lib/schemas";

export const metadata: Metadata = { title: "Company settings" };
export default async function Settings({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role } = await requireCompany((await params).company, "settings");
  if (role === "owner") return <><H1>Company settings</H1><SettingsForm company={c} /><H2>Invoice and bill approval</H2><DocumentLimitForm company={c} /><H2>Journal approval</H2><ApprovalLimitForm company={c} /></>;
  const facts: [string, string][] = [["Name", c.name], ["Email", c.email ?? "Not given"], ["Address", c.address ?? "Not given"], ["Financial year starts", YEAR_STARTS.find(([k]) => k === `${c.year_start_month}-${c.year_start_day}`)?.[1] ?? ""], ["VAT number", c.vat_number ?? "Not VAT registered"], ["Blocks VAT returns", c.vat_features.map((x) => VAT_FEATURES[x]).join(", ") || "Nothing"]];
  return <><H1>Company settings</H1><p className="text-soft">Only an owner can change these.</p><dl className="mt-4 grid gap-4 sm:grid-cols-2">{facts.map(([k, v]) => <div key={k}><dt className="text-sm text-soft">{k}</dt><dd className="whitespace-pre-line">{v}</dd></div>)}</dl></>;
}
