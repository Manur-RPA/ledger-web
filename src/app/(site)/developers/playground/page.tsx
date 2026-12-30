import type { Metadata } from "next";
import Link from "next/link";
import { Playground } from "@/components/playground";
import { Lead } from "@/components/site";
import { env } from "@/lib/env";

export const metadata: Metadata = { title: "API playground", description: "Send real requests to a test company and see the answers." };
export default function Page() { return <><Lead title="API playground"><p>Send real requests to your test company and see what comes back. New here? Start with the <Link className="text-brand underline" href="/developers">developer guide</Link>.</p></Lead><Playground site={env().site} /></>; }
