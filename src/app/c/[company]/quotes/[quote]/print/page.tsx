import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Paper } from "@/components/paper";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { quoteSheet } from "@/lib/paper";
import { requireQuote } from "@/lib/plans";

export const metadata: Metadata = { title: "Print quote" };
export default async function PrintQuote({ params }: { params: Promise<{ company: string; quote: string }> }) {
  const { company: c, quote: q } = await requireQuote(await params, "/print"), s = quoteSheet(q); if (!s) notFound();
  return <><div className="mb-6 flex flex-wrap gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><a href={`/c/${c.id}/quotes/${q.id}/pdf`} download>Download PDF</a></Button><Button asChild variant="outline"><Link href={`/c/${c.id}/quotes/${q.id}`}>Back</Link></Button></div><Paper {...s} /></>;
}
