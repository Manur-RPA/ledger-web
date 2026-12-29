import type { Metadata } from "next";
import { NewPayment } from "@/components/new-payment";
import type { Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "Record payment" };
export default function Page(p: { params: Promise<{ company: string }>; searchParams: Query }) { return <NewPayment {...p} side="purchases" />; }
