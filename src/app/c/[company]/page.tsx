import { redirect } from "next/navigation";

export default async function CompanyHome({ params }: { params: Promise<{ company: string }> }) { redirect(`/c/${encodeURIComponent((await params).company)}/invoices`); }
