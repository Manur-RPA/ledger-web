import type { Metadata } from "next";
import Link from "next/link";
import { Lead } from "@/components/site";
import { Button } from "@/components/ui/button";
import { Tick } from "@/components/ui/misc";

export const metadata: Metadata = { title: "Pricing", description: "What will be included, and when we will publish the price." };
const HAS = ["Every feature on the features page", "All four kinds of access, for as many people as you need", "Every report and download", "Your data back whenever you ask, in files you can open"];
const ASK: [string, string][] = [["When will I know the price?", "Before anyone is asked to pay. If you already have an account, we will tell you first, and you can choose not to carry on."], ["Will I need a card to start?", "No. The app can't take a card today."], ["What happens to my books if I leave?", "You can download your ledger, reports and lists first. The terms say how long we keep a copy."]];
export default function Pricing() { return <><Lead title="One plan, with everything in it"><p>We haven&apos;t set the price yet, and we would rather say so than show one that changes.</p></Lead>
  <div className="mx-auto grid max-w-6xl gap-12 px-5 md:grid-cols-2"><section className="reveal card rounded-[28px] p-8 sm:p-10"><h2 className="text-xl font-bold">What the plan includes</h2><ul className="mt-5 grid gap-3.5">{HAS.map((x) => <li key={x} className="flex gap-3"><Tick className="mt-0.5 text-brand" />{x}</li>)}</ul><Button asChild variant="next" className="mt-7"><Link href="/contact">Ask to be told the price</Link></Button></section>
    <dl className="grid content-start gap-4">{ASK.map(([q, a]) => <div key={q} className="reveal lift card p-6"><dt className="font-head text-lg font-bold">{q}</dt><dd className="mt-1 text-soft">{a}</dd></div>)}</dl></div></>; }
