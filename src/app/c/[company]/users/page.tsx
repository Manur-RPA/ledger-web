import type { Metadata } from "next";
import { z } from "zod";
import { CancelInvitation, InvitePerson, MemberControls } from "@/components/company-forms";
import { H1, H2, Table } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { ukTime } from "@/lib/format";
import { ROLES, roleSchema } from "@/lib/schemas";

export const metadata: Metadata = { title: "Users" };
export default async function Users({ params }: { params: Promise<{ company: string }> }) {
  const { company, role, user, db } = await requireCompany((await params).company, "users"), owner = role === "owner";
  const m = await db.from("company_members").select("user_id,role").eq("company_id", company.id); if (m.error) throw new Error("Users could not be loaded.");
  const members = z.array(z.object({ user_id: z.uuid(), role: roleSchema })).parse(m.data);
  const [p, i] = await Promise.all([db.from("profiles").select("id,full_name,email").in("id", members.map((x) => x.user_id)),
    owner ? db.from("invitations").select("id,email,role,expires_at").eq("company_id", company.id).is("accepted_at", null).is("revoked_at", null).order("created_at") : null]);
  if (p.error || i?.error) throw new Error("Users could not be loaded.");
  const people = new Map(z.array(z.object({ id: z.uuid(), full_name: z.string().nullable(), email: z.string() })).parse(p.data).map((x) => [x.id, x])), open = z.array(z.object({ id: z.uuid(), email: z.string(), role: roleSchema, expires_at: z.string() })).parse(i?.data ?? []);
  const rows = members.map((x) => { const q = people.get(x.user_id); return { ...x, email: q?.email ?? "", name: q?.full_name ?? q?.email ?? "Unknown" }; }).sort((a, b) => a.name.localeCompare(b.name));
  return (
    <>
      <H1>Users</H1>
      <Table head={owner ? ["Name", "Email", "Access"] : ["Name", "Email", "Role"]}>{rows.map((x) => <tr key={x.user_id}><td>{x.name}{x.user_id === user.id && " (you)"}</td><td>{x.email}</td><td>{owner ? <MemberControls company={company.id} user={x.user_id} name={x.name} role={x.role} /> : ROLES[x.role]}</td></tr>)}</Table>
      {owner && <><H2>Invite someone</H2><InvitePerson company={company.id} />{open.length > 0 && <><H2>Open invitations</H2><Table head={["Email", "Role", "Expires", ""]}>{open.map((x) => <tr key={x.id}><td>{x.email}</td><td>{ROLES[x.role]}</td><td>{ukTime(x.expires_at)}</td><td><CancelInvitation company={company.id} id={x.id} /></td></tr>)}</Table></>}</>}
      <H2>What each role can do</H2>
      <Table head={["Role", "Can do"]}><tr><td>Owner</td><td>Everything, including settings and users</td></tr><tr><td>Accountant</td><td>Accounting, approvals, period locking and the activity log</td></tr><tr><td>Bookkeeper</td><td>Daily transactions, payments, imports and VAT preparation</td></tr><tr><td>Read-only</td><td>View and export</td></tr></Table>
    </>
  );
}
