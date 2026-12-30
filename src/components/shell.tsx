"use client";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { ArrowLeftRight, BadgePoundSterling, BookOpenText, Building2, CalendarClock, CalendarDays, ChartColumn, CircleCheckBig, Clock3, CodeXml, CreditCard, FileMinus2, FilePlus2, FileText, Hourglass, House, Landmark, ListTree, NotebookPen, Package, PiggyBank, Receipt, ReceiptText, Scale, ScrollText, Settings, SlidersHorizontal, Truck, Undo2, UserRound, Users, WalletCards, WandSparkles, type LucideIcon } from "lucide-react";
import { useEffect, useRef, type ReactNode } from "react";
import { signOut } from "@/app/actions";
import { Find, type Rights } from "@/components/find";
import { Logo, Mark } from "@/components/mark";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/cn";

const ICONS: Record<string, LucideIcon> = { home: House, invoices: FileText, quotes: FilePlus2, "credit-notes": FileMinus2, "money-in": PiggyBank, customers: Users, items: Package, bills: ReceiptText, "supplier-credits": Undo2, expenses: Receipt, "money-out": WalletCards, suppliers: Truck, bank: Landmark, "bank-rules": WandSparkles, "vat/returns": BadgePoundSterling, "vat/adjustments": SlidersHorizontal, journals: NotebookPen, repeating: CalendarClock, accounts: ListTree, periods: CalendarDays,
  "reports/profit-and-loss": ChartColumn, "reports/balance-sheet": Scale, "reports/aged-debtors": Clock3, "reports/aged-creditors": Hourglass, "reports/trial-balance": ArrowLeftRight, "reports/general-ledger": BookOpenText, "reports/unused-credits": CreditCard, "reports/checks": CircleCheckBig, activity: ScrollText, "payment-options": CreditCard, users: UserRound, developers: CodeXml, settings: Settings };
export type Menu = [string, [string, string][]][];
export function TopBar({ companies = [], current, role, base, groups, rights }: { companies?: [string, string][]; current?: string; role?: string; base?: string; groups?: Menu; rights?: Rights }) {
  const router = useRouter();
  return (
    <header className="sticky top-0 z-10 flex flex-wrap items-center gap-2.5 border-b border-line bg-bg/85 px-4 py-3 backdrop-blur-md md:px-8 print:hidden">
      {current ? <Link href={`${base}/home`} aria-label="Home" className="md:hidden"><Mark className="size-9" /></Link> : <Logo />}
      {current && <select aria-label="Company" value={current} onChange={(e) => router.push(e.target.value ? `/c/${e.target.value}` : "/companies")} className="field min-h-[38px] max-w-[240px] rounded-[10px] border border-line bg-bg px-2 font-medium max-sm:max-w-[132px]">{companies.map(([id, n]) => <option key={id} value={id}>{n}</option>)}<option value="">All companies…</option></select>}
      <span className="flex-1" />{base && groups && rights && <Find base={base} groups={groups} rights={rights} />}{role && <span className="text-sm text-soft max-lg:hidden">{role}</span>}<Link href="/account" className={cn("press py-1 text-soft hover:text-brand", current && "max-lg:hidden")}>Your sign-in</Link><form action={signOut} className={current ? "max-sm:hidden" : undefined}><Button variant="outline">Sign out</Button></form>
    </header>
  );
}
const CLOSED = "closed-menu-groups";
/** A column on a wide screen, with groups that fold and stay as you left them. On a phone it folds away behind a button, and closes when a page opens. */
export function SideMenu({ base, groups }: { base: string; groups: Menu }) {
  const path = usePathname(), rail = useRef<HTMLElement>(null), on = (k: string) => path === `${base}/${k}` || path.startsWith(`${base}/${k}/`), all = groups.flatMap(([, l]) => l), current = all.find(([k]) => on(k))?.[1];
  const parts = () => [...(rail.current?.querySelectorAll<HTMLDetailsElement>("details[data-group]") ?? [])];
  useEffect(() => { try { const shut: unknown = JSON.parse(localStorage.getItem(CLOSED) ?? "[]"); if (Array.isArray(shut)) parts().forEach((d) => { if (shut.includes(d.dataset.group) && !d.querySelector("[aria-current]")) d.open = false; }); } catch { /* Storage can be switched off. The menu then stays open. */ } }, []);
  const keep = () => { try { localStorage.setItem(CLOSED, JSON.stringify(parts().filter((d) => !d.open).map((d) => d.dataset.group))); } catch { /* As above. */ } };
  const item = ([k, t]: [string, string]) => { const Icon = ICONS[k] ?? Building2; return <Link key={k} href={`${base}/${k}`} aria-current={on(k) ? "page" : undefined} className={cn("nav-item press flex items-center gap-3 rounded-xl px-3 py-2 max-md:py-2.5", on(k) ? "bg-brand font-semibold text-onbrand shadow-card" : "text-soft hover:bg-pick hover:text-brand")}><Icon aria-hidden className="size-[18px] flex-none" strokeWidth={1.9} />{t}</Link>; };
  return <>
    <nav ref={rail} aria-label="Main" className="border-r border-line bg-bg px-3 pb-6 max-md:hidden md:sticky md:top-0 md:h-screen md:w-[236px] md:flex-none md:overflow-y-auto print:hidden">
      <Link href={`${base}/home`} className="mb-3 block px-2.5 pb-2 pt-5"><Logo /></Link>
      {groups.map(([g, l]) => g ? <details key={g} open data-group={g} className="mt-1.5"><summary onClick={() => setTimeout(keep)} className="rounded-xl px-3 py-1.5 text-[12.5px] font-medium text-soft hover:text-brand">{g}</summary>{l.map((x) => item(x))}</details> : <div key="top">{l.map((x) => item(x))}</div>)}
    </nav>
    <details key={path} className="border-b border-line md:hidden print:hidden"><summary className="flex min-h-11 items-center px-4 font-medium">Menu{current && <span className="ml-2 text-soft">{current}</span>}</summary><nav aria-label="Main" className="grid grid-cols-2 px-2 pb-3">{groups.map(([g, l]) => <div key={g || "top"} className={g ? undefined : "col-span-2"}>{g && <p className="px-3 pb-1 pt-3 text-[13px] text-soft">{g}</p>}{l.map((x) => item(x))}</div>)}<div className="col-span-2 flex items-center gap-5 px-3 pt-4"><Link href="/account" className="py-2 text-brand underline">Your sign-in</Link><form action={signOut} className="sm:hidden"><Button variant="outline">Sign out</Button></form></div></nav></details>
  </>;
}
export const Page = ({ children }: { children: ReactNode }) => <main className="page-in mx-auto w-full max-w-4xl px-5 py-10">{children}</main>;
