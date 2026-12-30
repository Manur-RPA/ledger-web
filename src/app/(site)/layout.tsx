import type { Metadata } from "next";
import type { ReactNode } from "react";
import { SiteFooter, SiteHeader } from "@/components/site";
import { currentUser } from "@/lib/auth";
import { LAUNCHED } from "@/lib/config";

export const metadata: Metadata = { robots: { index: LAUNCHED, follow: LAUNCHED } };
export default async function SiteLayout({ children }: { children: ReactNode }) { return <div className="flex min-h-screen flex-col"><SiteHeader signedIn={!!(await currentUser())} /><main className="flex-1">{children}</main><SiteFooter /></div>; }
