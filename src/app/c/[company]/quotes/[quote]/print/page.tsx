import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Paper } from "@/components/paper";
import { PrintButton } from "@/components/print-button";
import { Button } from "@/components/ui/button";
import { ukDate } from "@/lib/format";
import { requireQuote } from "@/lib/plans";

export const metadata: Metadata = { title: "Print quote" };
export default async function PrintQuote({ params }: { params: Promise<{ company: string; quote: string }> }) {
  const { company: c, quote: q } = await requireQuote(await params, "/print"); if (!q.snapshot) notFound();
  return <><div className="mb-6 flex gap-2.5 print:hidden"><PrintButton /><Button asChild variant="outline"><Link href={`/c/${c.id}/quotes/${q.id}`}>Back</Link></Button></div>
    <Paper d={q} title="Quote" to="Quote for" total="Total" company={q.snapshot.company} contact={q.snapshot.contact} facts={[["Number", q.number], ["Date", ukDate(q.quote_date)], ["Valid until", ukDate(q.expires_on)], ["Your reference", q.reference]]} /><p className="mt-3 text-sm text-soft print:text-black">This is a quote, not a VAT invoice.</p></>;
}
