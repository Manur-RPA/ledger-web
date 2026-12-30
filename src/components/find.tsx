"use client";
import { useRouter } from "next/navigation";
import { useEffect, useMemo, useRef, useState } from "react";
import type { Menu } from "@/components/shell";
import { Button } from "@/components/ui/button";

export type Rights = { edits: boolean; books: boolean };
type Choice = { to: string; text: string; group: "New" | "Go to" | "Search" };
const MAKE: [string, string, keyof Rights][] = [["invoices/new", "Invoice", "edits"], ["quotes/new", "Quote", "edits"], ["money-in/new", "Money in from a customer", "edits"], ["bills/new", "Bill", "edits"], ["expenses/new", "Expense", "edits"], ["money-out/new", "Money out to a supplier", "edits"], ["contacts/new?side=sales", "Customer", "edits"], ["contacts/new?side=purchases", "Supplier", "edits"], ["credit-notes/new", "Credit note", "edits"], ["bank/transfer", "Bank transfer", "edits"], ["repeating/new?kind=invoice", "Repeating invoice", "edits"], ["items/new", "Product or service", "books"], ["journals/new", "Journal", "books"], ["bank-rules/new", "Bank rule", "books"]];
const LOOK: [string, string][] = [["invoices", "invoices"], ["bills", "bills"], ["customers", "customers"], ["suppliers", "suppliers"], ["quotes", "quotes"], ["journals", "journals"]];
/** One box to start something, open a page or search. Opened by the New button, the Find button, or Ctrl+K. */
export function Find({ base, groups, rights }: { base: string; groups: Menu; rights: Rights }) {
  const box = useRef<HTMLDialogElement>(null), input = useRef<HTMLInputElement>(null), router = useRouter(), [q, setQ] = useState(""), [at, setAt] = useState(0);
  const open = () => { setQ(""); setAt(0); box.current?.showModal(); input.current?.focus(); };
  useEffect(() => { const key = (e: KeyboardEvent) => { if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") { e.preventDefault(); if (box.current?.open) box.current.close(); else open(); } }; addEventListener("keydown", key); return () => removeEventListener("keydown", key); }, []);
  const found = useMemo(() => {
    const t = q.trim().toLowerCase(), all: Choice[] = [...MAKE.filter(([, , r]) => rights[r]).map(([to, text]): Choice => ({ to, text, group: "New" })), ...groups.flatMap(([, l]) => l).map(([to, text]): Choice => ({ to, text, group: "Go to" }))], fit = t ? all.filter((c) => t.replace(/^new /, "").split(/\s+/).every((w) => c.text.toLowerCase().includes(w))) : all.filter((c) => c.group === "New");
    return [...fit, ...(t.length > 1 ? LOOK.map(([to, text]): Choice => ({ to: `${to}?q=${encodeURIComponent(q.trim())}`, text: `Search ${text} for “${q.trim()}”`, group: "Search" })) : [])];
  }, [q, groups, rights]);
  const go = (c?: Choice) => { if (!c) return; box.current?.close(); router.push(`${base}/${c.to}`); }, move = (n: number) => { const next = (at + n + found.length) % found.length; setAt(next); document.getElementById(`find-${next}`)?.scrollIntoView({ block: "nearest" }); };
  return <>
    {rights.edits && <Button type="button" variant="next" onClick={open}><span aria-hidden className="text-lg leading-none">+</span>New</Button>}
    <button type="button" onClick={open} className="press field flex min-h-[38px] cursor-pointer items-center gap-3 rounded-[10px] border border-line bg-bg px-3 text-soft max-sm:min-h-11">Find<kbd className="rounded border border-line px-1.5 font-sans text-xs max-lg:hidden">Ctrl K</kbd></button>
    <dialog ref={box} className="find w-[min(560px,calc(100vw-24px))] rounded-3xl border border-line bg-bg p-0 text-ink shadow-2xl" aria-label="Find or start something" onClick={(e) => { if (e.target === box.current) box.current.close(); }}>
      <input ref={input} role="combobox" aria-expanded aria-controls="find-list" aria-activedescendant={found.length ? `find-${at}` : undefined} aria-label="Find or start something" placeholder="Type a page, a name or a number" value={q} maxLength={80} onChange={(e) => { setQ(e.target.value); setAt(0); }} className="w-full border-b border-line bg-transparent px-5 py-4 text-lg outline-none"
        onKeyDown={(e) => { if (e.key === "ArrowDown") { e.preventDefault(); move(1); } else if (e.key === "ArrowUp") { e.preventDefault(); move(-1); } else if (e.key === "Enter") { e.preventDefault(); go(found[at]); } }} />
      <ul id="find-list" role="listbox" aria-label="Choices" className="max-h-[52vh] overflow-y-auto p-2">{found.map((c, i) => <li key={c.to} id={`find-${i}`} role="option" aria-selected={i === at} onMouseMove={() => at !== i && setAt(i)} onClick={() => go(c)} className={`flex cursor-pointer items-center justify-between gap-4 rounded-[10px] px-3 py-2.5 ${i === at ? "bg-pick text-brand" : ""}`}><span className="min-w-0 truncate">{c.text}</span>{c.group !== "Search" && <span className="flex-none text-sm text-soft">{c.group}</span>}</li>)}{!found.length && <li className="px-3 py-6 text-center text-soft">Nothing fits. Try a shorter word.</li>}</ul>
    </dialog>
  </>;
}
