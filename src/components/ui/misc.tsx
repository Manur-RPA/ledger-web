import { CircleAlert, Info } from "lucide-react";
import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/** A tick that draws itself. */
export const Tick = ({ className }: { className?: string }) => <svg viewBox="0 0 20 20" className={cn("size-5 flex-none", className)} aria-hidden><circle cx="10" cy="10" r="9" fill="currentColor" opacity=".16" /><path className="tick" pathLength={1} d="m6 10.4 2.7 2.7 5.3-5.8" fill="none" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round" /></svg>;
export const Alert = ({ tone = "info", children }: { tone?: "info" | "bad" | "good"; children: ReactNode }) => (
  <div role={tone === "bad" ? "alert" : "status"} className={cn("my-3 flex gap-3 rounded-2xl border px-4 py-3", { info: "opens border-line bg-bg", bad: "shake border-transparent bg-badbg text-bad", good: "opens border-transparent bg-goodbg text-good" }[tone])}>{tone === "good" ? <Tick className="mt-px" /> : tone === "bad" ? <CircleAlert className="mt-0.5 size-[18px] flex-none" aria-hidden /> : <Info className="mt-0.5 size-[18px] flex-none text-brand" aria-hidden />}<div className="min-w-0 flex-1">{children}</div></div>
);
export const Table = ({ head, children }: { head: string[]; children: ReactNode }) => (
  <div className="rows card relative overflow-x-auto"><table className="w-full border-collapse text-[14.5px] [&_td]:border-t [&_td]:border-line [&_td]:px-4 [&_td]:py-3 [&_td]:align-top"><thead><tr>{head.map((h, i) => <th key={`${h}${i}`} scope="col" className={cn("whitespace-nowrap bg-head px-4 py-2.5 text-left text-[13px] font-medium text-soft", h.startsWith(">") && "text-right")}>{h.replace(/^>/, "")}</th>)}</tr></thead><tbody>{children}</tbody></table></div>
);
const title = "text-[29px] font-extrabold leading-tight";
export const H1 = ({ children }: { children: ReactNode }) => <h1 className={cn("mb-4", title)}>{children}</h1>;
export const H2 = ({ children }: { children: ReactNode }) => <h2 className="mb-3 mt-9 text-lg font-bold">{children}</h2>;

export const Tag = ({ tone = "info", children }: { tone?: "info" | "good" | "bad" | "pick"; children: ReactNode }) => <span className={cn("inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 py-0.5 text-[13px] font-medium", { info: "bg-head text-soft", good: "bg-goodbg text-good", bad: "bg-badbg text-bad", pick: "bg-pick text-brand" }[tone])}><span aria-hidden className="size-1.5 rounded-full bg-current" />{children}</span>;
export const Empty = ({ children }: { children: ReactNode }) => <div className="grid place-items-center gap-3 rounded-[20px] border border-dashed border-line bg-bg px-5 py-12 text-center text-soft"><svg viewBox="0 0 64 44" className="w-16 text-brand" aria-hidden><g fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round"><rect x="9" y="3" width="46" height="38" rx="8" opacity=".25" /><path className="draw" pathLength={1} d="M18 14h16M30 21h16" /><path className="draw" pathLength={1} d="M18 30h28M18 34h28" opacity=".5" /></g></svg><div>{children}</div></div>;
export const Bar = ({ title: t, children }: { title: ReactNode; children?: ReactNode }) => <div className="mb-5 flex flex-wrap items-center gap-2.5"><h1 className={cn("mr-auto flex flex-wrap items-center gap-3", title)}>{t}</h1>{children}</div>;
export const num = "text-right whitespace-nowrap";
/** A big figure that rolls into place. Screen readers get it whole. */
export const Roll = ({ children }: { children: string }) => <><span className="sr-only">{children}</span><span aria-hidden className="roll">{[...children].map((c, i) => <span key={i} style={{ "--n": i } as React.CSSProperties}>{c}</span>)}</span></>;
