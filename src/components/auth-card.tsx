import Link from "next/link";
import type { ReactNode } from "react";
import { Logo } from "@/components/mark";
import { H1 } from "@/components/ui/misc";

/** The form on one side, and one calm sentence on the other. Nothing here competes with signing in. */
export const AuthCard = ({ title, children }: { title: string; children: ReactNode }) => (
  <div className="min-h-screen lg:grid lg:grid-cols-[1fr_minmax(360px,42%)]">
    <main className="page-in mx-auto w-full max-w-[440px] px-5 py-10 lg:py-16"><Link href="/" className="mb-12 inline-block"><Logo /></Link><H1>{title}</H1>{children}</main>
    <aside className="flex-col justify-end bg-aubergine p-12 text-white max-lg:hidden lg:flex"><p className="max-w-sm font-head text-[34px] font-bold leading-[1.15]" style={{ fontStretch: "112%" }}>Every pound in.<br />Every pound out.<br /><span className="double-rule late">It balances.</span></p><p className="mt-9 max-w-sm text-lilac">Your password alone can&apos;t open your books. We ask for a code from your phone each time you sign in.</p></aside>
  </div>
);
