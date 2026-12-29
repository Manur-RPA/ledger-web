import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ContactForm } from "@/components/trade-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getTerms } from "@/lib/lists";
import type { Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "New contact" };
export default async function NewContact({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) { const { company, role, db } = await requireCompany((await params).company, "contacts/new"); if (role === "readonly") notFound(); const side = (await searchParams).side === "purchases" ? "purchases" : "sales"; return <><H1>New {side === "sales" ? "customer" : "supplier"}</H1><ContactForm company={company.id} side={side} limits={role !== "bookkeeper"} terms={await getTerms(db, company.id)} /></>; }
