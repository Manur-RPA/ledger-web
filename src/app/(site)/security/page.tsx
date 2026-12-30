import type { Metadata } from "next";
import Link from "next/link";
import { Lead } from "@/components/site";

export const metadata: Metadata = { title: "Security", description: "How your books are protected, and what is still to be done." };
const HOW: [string, string][] = [
  ["Two steps to sign in", "A password alone opens nothing. Everyone also needs a code from an app on their phone. The database checks this again each time it is asked for anything."],
  ["Each company is kept apart", "The rules that separate one company from another are in the database itself, not only on the screen. A company you can't open looks exactly like one that doesn't exist."],
  ["Posted entries are permanent", "Nobody can edit or delete a posted entry through the app. Corrections are new entries, with a reason."],
  ["Two people for big decisions", "You choose an amount. Above it, the person who prepared something can't be the one who approves it."],
  ["A record of who did what", "Every change is written to an activity log that can't be altered from the app."],
  ["No bank logins", "We never ask for your online banking password. Statements come in as files, and card numbers in them are hidden before they are saved."],
  ["Limits on guessing", "Repeated sign-in attempts are slowed and then stopped, both by the app and by the login service behind it."],
];
export default function Security() { return <><Lead title="Your books, and nobody else's"><p>What protects them today, in plain words, and what isn&apos;t finished.</p></Lead>
  <div className="mx-auto max-w-6xl px-5"><dl>{HOW.map(([h, t]) => <div key={h} className="grid gap-x-12 gap-y-1 border-t border-line py-7 md:grid-cols-[300px_1fr]"><dt className="font-head text-lg font-bold">{h}</dt><dd className="max-w-2xl text-soft">{t}</dd></div>)}</dl>
    <section className="mt-6 border-l-4 border-marigold bg-head px-7 py-6"><h2 className="text-xl font-bold">Still to do before we open to everyone</h2><p className="mt-2 max-w-2xl">An independent security test, a practice run of restoring from backup, and virus scanning of uploaded files. We won&apos;t say these are done until they are.</p></section>
    <p className="mt-10 max-w-2xl">Found a weakness? <Link className="text-brand underline" href="/contact">Tell us</Link> before you tell anyone else, and give us a fair chance to fix it. Please don&apos;t open anyone else&apos;s data to prove it.</p></div></>; }
