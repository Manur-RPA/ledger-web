import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { z } from "zod";
import { Page, TopBar } from "@/components/shell";
import { Button } from "@/components/ui/button";
import { Alert, H1 } from "@/components/ui/misc";
import { requireTwoStep } from "@/lib/auth";
import { ROLES, roleSchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Your companies" };
export default async function Companies() {
  const user = await requireTwoStep("/companies"), db = await supabase();
  const [c, m, o, left, staff] = await Promise.all([db.from("companies").select("id,name").order("name"), db.from("company_members").select("company_id,role").eq("user_id", user.id), db.from("organisation_members").select("role").eq("role", "owner"), db.schema("api").rpc("recovery_codes_left"), db.schema("api").rpc("staff_companies", { p_limit: 1 })]);
  if (c.error || m.error || o.error) throw new Error("Your companies could not be loaded.");
  const companies = z.array(z.object({ id: z.uuid(), name: z.string() })).parse(c.data), roles = new Map(z.array(z.object({ company_id: z.uuid(), role: roleSchema })).parse(m.data).map((x) => [x.company_id, x.role]));
  if (!companies.length) redirect("/companies/new");
  return <><TopBar /><Page><H1>Your companies</H1>{left.data === 0 && <Alert>You have no recovery codes. If you lose your phone, you could be locked out. <Link className="text-brand underline" href="/account">Make them now</Link>.</Alert>}<ul className="my-4 grid gap-2">{companies.map(({ id, name }) => { const r = roles.get(id); return <li key={id}><Link href={`/c/${id}`} className="flex justify-between gap-3 rounded-[10px] border border-line px-4 py-3.5 hover:border-brand"><strong className="font-medium">{name}</strong><span className="text-soft">{r && ROLES[r]}</span></Link></li>; })}</ul>{o.data.length > 0 && <Button asChild><Link href="/companies/new">New company</Link></Button>}{!staff.error && <p className="mt-6"><Link className="text-brand underline" href="/staff">API licences for all customers</Link></p>}</Page></>;
}
