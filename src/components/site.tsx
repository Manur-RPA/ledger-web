import Link from "next/link";
import type { ReactNode } from "react";
import { Logo } from "@/components/mark";
import { Button } from "@/components/ui/button";
import { LAUNCHED, OPERATOR, TERMS_VERSION } from "@/lib/config";
import { ukDate } from "@/lib/format";

const NAV: [string, string][] = [["/features", "Features"], ["/pricing", "Pricing"], ["/security", "Security"], ["/developers", "Developers"], ["/help", "Help"]];
const FOOT: [string, [string, string][]][] = [["Product", [["/features", "Features"], ["/pricing", "Pricing"], ["/security", "Security"], ["/developers", "Developers"]]], ["Support", [["/help", "Help"], ["/contact", "Contact us"], ["/login", "Sign in"]]], ["Legal", [["/terms", "Terms"], ["/privacy", "Privacy"], ["/cookies", "Cookies"], ["/data-processing", "Data processing"]]]];
export const SiteHeader = ({ signedIn }: { signedIn: boolean }) => <header className="sticky top-0 z-20 bg-page/85 backdrop-blur-md"><div className="mx-auto flex max-w-6xl flex-wrap items-center gap-x-6 gap-y-2 px-5 py-3.5">
  <Link href="/"><Logo /></Link><nav aria-label="Website" className="order-3 flex w-full gap-5 overflow-x-auto md:order-none md:w-auto md:flex-1">{NAV.map(([to, t]) => <Link key={to} href={to} className="press py-1 text-soft hover:text-brand">{t}</Link>)}</nav>
  <div className="ml-auto flex items-center gap-2.5">{signedIn ? <Button asChild variant="next"><Link href="/companies">Open your books</Link></Button> : <><Button asChild variant="outline"><Link href="/login">Sign in</Link></Button><Button asChild variant="next" className="max-sm:hidden"><Link href="/signup">Create an account</Link></Button></>}</div></div></header>;
export const SiteFooter = () => <footer className="mt-24 px-3 pb-3 sm:px-5 sm:pb-5"><div className="on-dark mx-auto max-w-[1360px] rounded-[32px] bg-forest text-mist"><div className="mx-auto grid max-w-6xl gap-10 px-5 py-14 sm:grid-cols-[1.6fr_1fr_1fr_1fr]"><div className="text-white"><Logo /><p className="mt-4 max-w-xs text-mist">Bookkeeping and VAT for UK businesses, and the accountants who look after them.</p></div>{FOOT.map(([h, l]) => <nav key={h} aria-label={h}><p className="mb-2 font-medium text-white">{h}</p>{l.map(([to, t]) => <Link key={to} href={to} className="block py-1 hover:text-white hover:underline">{t}</Link>)}</nav>)}</div>
  {OPERATOR.name && <p className="mx-auto max-w-6xl px-5 pb-8 text-sm text-mist-soft">{OPERATOR.name}{OPERATOR.number && `, company number ${OPERATOR.number}`}{OPERATOR.address && `. ${OPERATOR.address}`}</p>}</div></footer>;
export const Lead = ({ title, children }: { title: string; children: ReactNode }) => <div className="mx-auto max-w-6xl px-5 pb-10 pt-16"><h1 className="max-w-3xl pop text-[clamp(36px,5.6vw,60px)] font-extrabold leading-[1.02] tracking-[-.03em]">{title}</h1><div className="pop mt-5 max-w-2xl text-lg text-soft" style={{ "--n": 2 } as React.CSSProperties}>{children}</div></div>;

/** A gap that the owner must fill in before launch. */
export const gap = (k: keyof typeof OPERATOR, words: string) => OPERATOR[k] ?? `[${words}]`;
export type Clause = [string, (string | string[])[]];
/** A legal page: numbered clauses, because people refer to them by number. */
export const Legal = ({ title, intro, clauses }: { title: string; intro: string; clauses: Clause[] }) => <div className="mx-auto max-w-6xl px-5 pt-16"><h1 className="text-[clamp(30px,4.5vw,44px)] font-extrabold leading-tight">{title}</h1><p className="mt-3 text-soft">Version of {ukDate(TERMS_VERSION)}</p>
  {!LAUNCHED && <p role="note" className="mt-5 max-w-3xl rounded-2xl border border-line bg-pick px-4 py-3">This is a draft for a solicitor to check. It isn&apos;t in force yet, and the parts in [brackets] still have to be filled in.</p>}
  <div className="mt-10 grid gap-12 lg:grid-cols-[230px_minmax(0,1fr)]"><nav aria-label="On this page" className="self-start text-sm max-lg:hidden lg:sticky lg:top-24"><ol className="grid gap-2">{clauses.map(([h], i) => <li key={h}><a className="text-soft hover:text-brand hover:underline" href={`#c${i + 1}`}>{i + 1}. {h}</a></li>)}</ol></nav>
    <div className="card max-w-[76ch] p-6 text-[16px] leading-relaxed sm:p-10"><p className="text-lg">{intro}</p>{clauses.map(([h, body], i) => <section key={h} id={`c${i + 1}`} className="scroll-mt-24 pt-9"><h2 className="mb-2 text-xl font-bold">{i + 1}. {h}</h2>{body.map((x, n) => (Array.isArray(x) ? <ul key={n} className="my-3 list-disc space-y-1.5 pl-5 marker:text-brand">{x.map((y) => <li key={y}>{y}</li>)}</ul> : <p key={n} className="my-3">{x}</p>))}</section>)}</div></div></div>;
