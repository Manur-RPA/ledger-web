import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ImportForm } from "@/components/list-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { vatCodes } from "@/lib/trade";

export const metadata: Metadata = { title: "Import products and services" };
export default async function ImportItems({ params }: { params: Promise<{ company: string }> }) { const { company: c, role, db } = await requireCompany((await params).company, "items/import"); if (role !== "owner" && role !== "accountant") notFound(); return <><H1>Import products and services</H1><p className="mb-4 text-soft">Import the chart of accounts first, so each product finds its account. Nothing is saved until you press Import.</p><ImportForm company={c.id} kind="items" vat={await vatCodes(db, c.id)} /></>; }
