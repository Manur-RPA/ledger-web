"use client";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { signOut } from "@/app/actions";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/cn";
import { APP_NAME } from "@/lib/config";

export function TopBar({ companies = [], current, role }: { companies?: [string, string][]; current?: string; role?: string }) {
  const router = useRouter();
  return (
    <header className="sticky top-0 z-10 print:hidden flex flex-wrap items-center gap-3 border-b border-line bg-bg px-4 py-2">
      <strong className="font-semibold max-sm:hidden">{APP_NAME}</strong>
      {current && <select aria-label="Company" value={current} onChange={(e) => router.push(e.target.value ? `/c/${e.target.value}` : "/companies")} className="min-h-[38px] max-w-[260px] rounded-[5px] border border-line bg-bg px-2 font-medium">{companies.map(([id, n]) => <option key={id} value={id}>{n}</option>)}<option value="">All companies…</option></select>}
      <span className="flex-1" />{role && <span className="text-sm text-soft">{role}</span>}<form action={signOut}><Button variant="outline">Sign out</Button></form>
    </header>
  );
}
export type Menu = [string, [string, string][]][];
/** A column on a wide screen. On a phone it folds away behind a button, and closes when a page opens. */
export function SideMenu({ base, groups }: { base: string; groups: Menu }) {
  const path = usePathname(), on = (k: string) => path === `${base}/${k}` || path.startsWith(`${base}/${k}/`), all = groups.flatMap(([, l]) => l), current = all.find(([k]) => on(k))?.[1];
  const list = (cls: string) => <div className={cls}>{groups.map(([g, l]) => <div key={g}><p className="px-3 pb-1 pt-3 text-[13px] text-soft">{g}</p>{l.map(([k, t]) => <Link key={k} href={`${base}/${k}`} aria-current={on(k) ? "page" : undefined} className={cn("block rounded-[5px] px-3 py-1.5 hover:bg-head max-md:py-2.5", on(k) && "bg-pick font-semibold text-brand")}>{t}</Link>)}</div>)}</div>;
  return <>
    <nav aria-label="Main" className="border-line px-2 pb-4 max-md:hidden md:min-h-[calc(100vh-56px)] md:w-[186px] md:flex-none md:border-r print:hidden">{list("")}</nav>
    <details key={path} className="border-b border-line md:hidden print:hidden"><summary className="flex min-h-11 cursor-pointer items-center px-4 font-medium">Menu{current && <span className="ml-2 text-soft">{current}</span>}</summary><nav aria-label="Main">{list("grid grid-cols-2 px-2 pb-3")}</nav></details>
  </>;
}
export const Page = ({ children }: { children: ReactNode }) => <main className="mx-auto w-full max-w-4xl px-5 py-8">{children}</main>;
