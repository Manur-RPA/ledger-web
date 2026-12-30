import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

export const Alert = ({ tone = "info", children }: { tone?: "info" | "bad" | "good"; children: ReactNode }) => (
  <div role={tone === "bad" ? "alert" : "status"} className={cn("opens my-3 rounded-md border px-3.5 py-2.5", { info: "border-line bg-head", bad: "border-transparent bg-badbg text-bad", good: "border-transparent bg-goodbg text-good" }[tone])}>{children}</div>
);
export const Table = ({ head, children }: { head: string[]; children: ReactNode }) => (
  <div className="rows relative overflow-x-auto rounded-md border border-line"><table className="w-full border-collapse text-[14.5px] [&_td]:border-t [&_td]:border-line [&_td]:px-3 [&_td]:py-2 [&_td]:align-top"><thead><tr>{head.map((h, i) => <th key={`${h}${i}`} scope="col" className={cn("whitespace-nowrap bg-head px-3 py-2 text-left text-[13.5px] font-medium text-soft", h.startsWith(">") && "text-right")}>{h.replace(/^>/, "")}</th>)}</tr></thead><tbody>{children}</tbody></table></div>
);
export const H1 = ({ children }: { children: ReactNode }) => <h1 className="mb-3 text-[27px] font-bold leading-tight">{children}</h1>;
export const H2 = ({ children }: { children: ReactNode }) => <h2 className="mb-2 mt-9 text-lg font-semibold">{children}</h2>;

export const Tag = ({ tone = "info", children }: { tone?: "info" | "good" | "bad" | "pick"; children: ReactNode }) => <span className={cn("inline-block whitespace-nowrap rounded-full px-2.5 text-[13px]", { info: "bg-head", good: "bg-goodbg text-good", bad: "bg-badbg text-bad", pick: "bg-pick text-brand" }[tone])}>{children}</span>;
export const Empty = ({ children }: { children: ReactNode }) => <div className="rounded-md border border-dashed border-line px-5 py-10 text-center text-soft">{children}</div>;
export const Bar = ({ title, children }: { title: ReactNode; children?: ReactNode }) => <div className="mb-4 flex flex-wrap items-center gap-2.5"><h1 className="mr-auto text-[27px] font-bold leading-tight">{title}</h1>{children}</div>;
export const num = "text-right whitespace-nowrap";
