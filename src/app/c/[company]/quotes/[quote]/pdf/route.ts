import { notFound } from "next/navigation";
import { fileName, quoteSheet } from "@/lib/paper";
import { pdfResponse } from "@/lib/pdf";
import { requireQuote } from "@/lib/plans";

export async function GET(_: Request, { params }: { params: Promise<{ company: string; quote: string }> }) { const { quote } = await requireQuote(await params, ""), s = quoteSheet(quote); if (!s) notFound(); return pdfResponse(s, fileName(s)); }
