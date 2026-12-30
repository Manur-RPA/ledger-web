"use client";
import { useState } from "react";
import { formatPence, parsePence } from "@/lib/money";

const RATES: [string, number][] = [["Standard 20%", 2000], ["Reduced 5%", 500], ["Zero rated", 0]];
/** An illustration for the front page, with an invented sale. The app itself works out every amount in the database. */
export function BalanceDemo() {
  const [typed, setTyped] = useState("1,000.00"), [rate, setRate] = useState(2000), net = Math.min(parsePence(typed) ?? 0, 999_999_999), vat = Math.round((net * rate) / 10_000), total = net + vat;
  const rows: [string, number, number, number][] = [["Trade debtors", total, 0, 0], ["Sales", 0, net, 1], ...(vat ? [["VAT you owe", 0, vat, 2] as [string, number, number, number]] : [])], box = "field mt-1 w-full rounded-[5px] border border-aubergine-up bg-aubergine px-3 py-2.5 text-white";
  return <div className="on-dark relative rounded-[3px] bg-[#1e122e] p-6 text-white sm:p-8">
    <div className="grid grid-cols-2 gap-4"><label className="text-sm text-lilac">You invoice, before VAT<span className="relative block"><span aria-hidden className="absolute left-3 top-[15px] text-lilac-soft">£</span><input inputMode="decimal" value={typed} maxLength={14} onChange={(e) => setTyped(e.target.value)} className={`${box} pl-7 text-lg`} /></span></label><label className="text-sm text-lilac">VAT rate<select value={rate} onChange={(e) => setRate(Number(e.target.value))} className={`${box} min-h-[50px]`}>{RATES.map(([t, r]) => <option key={r} value={r}>{t}</option>)}</select></label></div>
    <table className="mt-7 w-full border-collapse text-[15px]"><caption className="pb-3 text-left text-sm text-lilac">What it writes in your books</caption><thead><tr className="text-sm text-lilac-soft"><th scope="col" className="pb-2 text-left font-normal">Account</th><th scope="col" className="pb-2 text-right font-normal">Debit</th><th scope="col" className="pb-2 text-right font-normal">Credit</th></tr></thead>
      <tbody>{rows.map(([name, dr, cr, n]) => <tr key={name} className="entry hover:!bg-transparent" style={{ "--n": n, "--from": dr ? "-14px" : "14px" } as React.CSSProperties}><th scope="row" className="border-t border-aubergine-up py-2.5 text-left font-normal">{name}</th>{[dr, cr].map((v, i) => <td key={i} className="border-t border-aubergine-up py-2.5 text-right">{v > 0 && <span key={v} className="changed px-1">{formatPence(v)}</span>}</td>)}</tr>)}</tbody>
      <tfoot aria-live="polite"><tr className="text-lg font-semibold"><th scope="row" className="border-t border-lilac-soft pb-4 pt-3 text-left">Balanced</th>{[0, 1].map((i) => <td key={i} className="border-t border-lilac-soft pb-4 pt-3 text-right"><span key={total} className="double-rule late px-1">{formatPence(total)}</span></td>)}</tr></tfoot></table>
    <p className="mt-3 text-sm text-lilac-soft">Try it: change the amount or the rate.</p></div>;
}
