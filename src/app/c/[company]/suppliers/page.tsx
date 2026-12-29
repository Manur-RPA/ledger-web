import type { Metadata } from "next";
import { ContactList } from "@/components/trade-view";
import type { Query } from "@/lib/ledger";

export const metadata: Metadata = { title: "Suppliers" };
export default function Page(p: { params: Promise<{ company: string }>; searchParams: Query }) { return <ContactList {...p} side="purchases" />; }
