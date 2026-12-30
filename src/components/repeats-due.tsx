import Link from "next/link";
import { z } from "zod";
import { Alert } from "@/components/ui/misc";
import type { Db } from "@/lib/ledger";
import { single } from "@/lib/reports";

/** A reminder where people already look, because repeating entries are made when someone asks for them. */
export async function RepeatsDue({ db, company }: { db: Db; company: string }) {
  const n = await single(db, "repeats_due", { p_company: company }, z.number());
  return n ? <Alert>{n === 1 ? "1 repeating entry is" : `${n} repeating entries are`} due. <Link className="underline" href={`/c/${company}/repeating`}>Make the drafts</Link></Alert> : null;
}
