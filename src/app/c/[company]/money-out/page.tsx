import type { Metadata } from "next";
import { PaymentList } from "@/components/trade-view";
import type { Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "Money out" };
export default function Page(p: { params: Promise<{ company: string }>; searchParams: Query }) { return <PaymentList {...p} side="purchases" />; }
