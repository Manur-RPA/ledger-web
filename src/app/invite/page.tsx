import type { Metadata } from "next";
import { AuthCard } from "@/components/auth-card";
import { InviteForm } from "@/components/auth-forms";
import { currentUser } from "@/lib/auth";

export const metadata: Metadata = { title: "Invitation" };
export default async function Invite() {
  const user = await currentUser();
  return <AuthCard title="You've been invited">{user && <p className="mb-4 text-soft">Signed in as {user.email}</p>}<InviteForm signedIn={!!user?.twoStep} /></AuthCard>;
}
