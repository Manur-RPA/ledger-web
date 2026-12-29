import "server-only";
import { notFound, redirect } from "next/navigation";
import { cache } from "react";
import { z } from "zod";
import { companyRow, roleSchema, type Role } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const claimsSchema = z.object({ sub: z.uuid(), email: z.string(), aal: z.string().optional() });

/** The signed-in user from a verified token, or null. */
export const currentUser = cache(async () => {
  const { data } = await (await supabase()).auth.getClaims();
  const c = claimsSchema.safeParse(data?.claims);
  return c.success ? { id: c.data.sub, email: c.data.email, twoStep: c.data.aal === "aal2" } : null;
});
export async function requirePassword(next: string) {
  return (await currentUser()) ?? redirect(`/login?next=${encodeURIComponent(next)}`);
}
/** Every page with company data starts here. The database checks the same things again. */
export async function requireTwoStep(next: string) {
  const user = await requirePassword(next);
  if (!user.twoStep) redirect(`/two-step?next=${encodeURIComponent(next)}`);
  return user;
}
/** A company the user can't open looks exactly like one that doesn't exist. */
export async function requireCompany(id: string, page: string) {
  if (!z.uuid().safeParse(id).success) notFound();
  const user = await requireTwoStep(`/c/${id}/${page}`), db = await supabase();
  const [company, member] = await Promise.all([
    db.from("companies").select("*").eq("id", id).maybeSingle(),
    db.from("company_members").select("role").eq("company_id", id).eq("user_id", user.id).maybeSingle(),
  ]);
  if (company.error || member.error) throw new Error("The company could not be loaded.");
  if (!company.data || !member.data) notFound();
  const role: Role = roleSchema.parse(member.data.role);
  return { user, role, company: companyRow.parse(company.data), db };
}
