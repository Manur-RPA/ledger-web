import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { LicenceForm } from "@/components/staff-forms";
import { TopBar } from "@/components/shell";
import { Pager } from "@/components/trade-view";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Empty, H1, num, Table, Tag } from "@/components/ui/misc";
import { requireTwoStep } from "@/lib/auth";
import { today, ukDate } from "@/lib/format";
import { one, type Query } from "@/lib/ledger";
import { staffRow } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";
import { skipOf } from "@/lib/trade";
import { z } from "zod";

export const metadata: Metadata = { title: "API licences", robots: { index: false } };
const SIZE = 50;
/** For the people who run the service. To anyone else, this page doesn't exist. */
export default async function Staff({ searchParams }: { searchParams: Query }) {
  await requireTwoStep("/staff"); const q = await searchParams, search = one(q.q).slice(0, 100), skip = skipOf(q.skip), { data, error } = await (await supabase()).schema("api").rpc("staff_companies", { p_search: search || null, p_offset: skip, p_limit: SIZE + 1 }); if (error?.code === "P0001") notFound(); if (error) throw new Error("The companies could not be loaded.");
  const all = z.array(staffRow).parse(data), now = today(), year = `${Number(now.slice(0, 4)) + 1}${now.slice(4)}`.replace("-02-29", "-02-28");
  return <><TopBar /><main className="page-in mx-auto w-full max-w-6xl px-5 py-10"><H1>API licences</H1><p className="mb-4 max-w-2xl text-soft">Live companies and their licences. You can&apos;t see inside a company from here. Each change is in the customer&apos;s activity log, with your name.</p>
    <form className="mb-4 flex flex-wrap items-end gap-3"><Input label="Search company or organisation" name="q" defaultValue={search} /><Button variant="outline">Search</Button></form>
    {all.length ? <Table head={["Company", "Licence", ">Keys", ">Requests, 30 days", "Note", ""]}>{all.slice(0, SIZE).map((c) => <tr key={c.id}><td><strong className="font-medium">{c.name}</strong><br /><span className="text-sm text-soft">{c.organisation}, since {ukDate(c.created_at)}</span></td><td>{c.active ? <Tag tone="good">Active</Tag> : <Tag>{c.ends_on ? "Ended" : "None"}</Tag>}{c.ends_on && <span className="block text-sm text-soft">{c.active ? "Until" : "On"} {ukDate(c.ends_on)}{c.active && <><br />{c.per_minute} a minute, {c.per_day?.toLocaleString("en-GB")} a day</>}</span>}</td><td className={num}>{c.working_keys}</td><td className={num}>{c.requests.toLocaleString("en-GB")}</td><td>{c.note}</td><td><LicenceForm key={`${c.ends_on}${c.per_minute}${c.per_day}${c.note}`} c={c} year={year} /></td></tr>)}</Table> : <Empty>{search ? "Nothing matches." : "No companies yet."}</Empty>}<Pager skip={skip} size={SIZE} more={all.length > SIZE} params={{ q: search }} /></main></>;
}
