import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { ContactForm } from "@/components/trade-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getTerms } from "@/lib/lists";
import { CONTACT_COLUMNS, contactRow } from "@/lib/schemas";

export const metadata: Metadata = { title: "Edit contact" };
export default async function EditContact({ params }: { params: Promise<{ company: string; contact: string }> }) { const p = await params, { company, role, db } = await requireCompany(p.company, `contacts/${p.contact}/edit`); if (role === "readonly" || !z.uuid().safeParse(p.contact).success) notFound(); const { data, error } = await db.from("contacts").select(CONTACT_COLUMNS).eq("company_id", company.id).eq("id", p.contact).maybeSingle(); if (error) throw new Error("The contact could not be loaded."); if (!data) notFound(); const c = contactRow.parse(data); return <><H1>Edit {c.name}</H1><ContactForm key={c.version} company={company.id} contact={c} side={c.is_customer ? "sales" : "purchases"} limits={role !== "bookkeeper"} terms={await getTerms(db, company.id)} /></>; }
