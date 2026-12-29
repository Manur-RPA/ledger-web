import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { JournalEditor } from "@/components/ledger-forms";
import { H1 } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { today } from "@/lib/format";
import { getAccounts } from "@/lib/ledger";
import { money } from "@/lib/money";

export const metadata: Metadata = { title: "New journal" };
export default async function NewJournal({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "journals/new"); if (role !== "owner" && role !== "accountant") notFound(); const limit = c.journal_approval_limit;
  return <><H1>New journal</H1>{limit !== null && <p className="mb-4 text-soft">{limit ? `Journals of ${money(limit)} or more` : "All journals"} wait for approval before they post.</p>}<JournalEditor company={c.id} accounts={await getAccounts(db, c.id)} kind="manual" date={today()} /></>;
}
