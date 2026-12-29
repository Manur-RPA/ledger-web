import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { AuthCard } from "@/components/auth-card";
import { ResetForm } from "@/components/auth-forms";
import { requirePassword } from "@/lib/auth";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Choose a new password" };
export default async function Reset() {
  const user = await requirePassword("/reset-password"), { data } = await (await supabase()).auth.mfa.listFactors();
  if (!user.twoStep && data?.totp.length) redirect("/two-step?next=/reset-password");
  return <AuthCard title="Choose a new password"><ResetForm /></AuthCard>;
}
