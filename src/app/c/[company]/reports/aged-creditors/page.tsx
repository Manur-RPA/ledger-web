import type { Metadata } from "next";
import { Aged } from "@/components/trade-view";
import type { Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "Aged creditors" };
export default function Page(p: { params: Promise<{ company: string }>; searchParams: Query }) { return <Aged {...p} side="purchases" />; }
