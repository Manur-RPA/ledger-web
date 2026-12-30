import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { QuoteEditor } from "@/components/plan-forms";
import { Alert, H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { one, type Query } from "@/lib/ledger";
import { editorLists } from "@/lib/plans";

export const metadata: Metadata = { title: "New quote" };
export default async function NewQuote({ params, searchParams }: { params: Promise<{ company: string }>; searchParams: Query }) {
  const { company: c, role, db } = await requireCompany((await params).company, "quotes/new"); if (role === "readonly") notFound(); const contact = one((await searchParams).contact), lists = await editorLists(db, c.id, "sales", contact);
  return <><H1>New quote</H1>{!lists.contacts.length && <Alert><Link className="underline" href={`/c/${c.id}/contacts/new?side=sales`}>Add a customer</Link> first.</Alert>}<QuoteEditor {...lists} contact={contact} /></>;
}
