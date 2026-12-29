import type { Metadata } from "next";
import { z } from "zod";
import { NewCompanyForm, OrganisationForm } from "@/components/company-forms";
import { Page, TopBar } from "@/components/shell";
import { H1 } from "@/components/ui/misc";
import { requireTwoStep } from "@/lib/auth";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "New company" };
export default async function NewCompany() {
  await requireTwoStep("/companies/new"); const db = await supabase();
  const [m, o] = await Promise.all([db.from("organisation_members").select("organisation_id").eq("role", "owner"), db.from("organisations").select("id,name").order("name")]);
  if (m.error || o.error) throw new Error("Your organisations could not be loaded.");
  const mine = new Set(m.data.map((x) => String(x.organisation_id))), list = z.array(z.object({ id: z.uuid(), name: z.string() })).parse(o.data).filter((x) => mine.has(x.id)).map((x): [string, string] => [x.id, x.name]);
  return <><TopBar /><Page>{list.length ? <><H1>New company</H1><NewCompanyForm organisations={list} /></> : <><H1>Welcome</H1><p className="mb-4">First, name your organisation. If someone invited you to their company, open the invitation link they sent you instead.</p><OrganisationForm /></>}</Page></>;
}
