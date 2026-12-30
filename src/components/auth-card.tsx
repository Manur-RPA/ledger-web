import Link from "next/link";
import type { ReactNode } from "react";
import { Logo } from "@/components/mark";
import { H1 } from "@/components/ui/misc";

/** The form on one side, and one calm picture on the other. Nothing here competes with signing in. */
export const AuthCard = ({ title, children }: { title: string; children: ReactNode }) => (
  <div className="min-h-screen lg:grid lg:grid-cols-[1fr_minmax(380px,44%)]">
    <main className="page-in mx-auto w-full max-w-[480px] px-5 py-10 lg:py-16"><Link href="/" className="mb-9 inline-block"><Logo /></Link><div className="card p-6 sm:p-8"><H1>{title}</H1>{children}</div></main>
    <aside className="p-3 max-lg:hidden"><div className="on-dark ledger-lines drift relative flex h-full flex-col justify-between overflow-hidden rounded-[28px] bg-forest p-10 text-white"><div aria-hidden className="absolute -right-32 -top-32 size-[460px] rounded-full bg-[radial-gradient(circle,rgb(127_227_178/.3),transparent_65%)]" />
      <div aria-hidden className="floats relative ml-auto w-[290px] rounded-3xl bg-white/10 p-6 ring-1 ring-white/15 backdrop-blur"><svg viewBox="0 0 240 90" className="w-full"><path className="draw" pathLength={1} d="M4 74C34 70 40 48 66 52s38 18 62 2 34-40 60-34 28 8 48-14" fill="none" stroke="#7fe3b2" strokeWidth="4" strokeLinecap="round" /></svg>{[72, 54, 88].map((w, i) => <span key={w} className="mt-4 flex justify-between gap-5"><span className="bar h-2.5 rounded-full bg-white/25" style={{ width: `${w}px` }} /><span className="bar h-2.5 rounded-full bg-leaf/70" style={{ width: `${36 + i * 8}px` }} /></span>)}</div>
      <div className="relative"><p className="pop max-w-sm font-head text-[42px] font-extrabold leading-[1.08] tracking-[-.03em]">Every pound in.<br />Every pound out.<br /><span className="double-rule late">It balances.</span></p><p className="mt-9 max-w-sm text-mist">Your password alone can&apos;t open your books. We ask for a code from your phone each time you sign in.</p></div></div></aside>
  </div>
);
