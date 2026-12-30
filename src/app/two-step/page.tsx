import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { signOut } from "@/app/actions";
import { LostPhone } from "@/components/account-forms";
import { AuthCard } from "@/components/auth-card";
import { TwoStepForm } from "@/components/auth-forms";
import { Button } from "@/components/ui/button";
import { requirePassword } from "@/lib/auth";
import { safePath } from "@/lib/paths";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Two-step login" };
export default async function TwoStep({ searchParams }: { searchParams: Promise<{ next?: string | string[] }> }) {
  const next = safePath((await searchParams).next), user = await requirePassword("/two-step"); if (user.twoStep) redirect(next);
  const { data, error } = await (await supabase()).auth.mfa.listFactors(); if (error) throw new Error("Two-step login could not be loaded.");
  return <AuthCard title="Two-step login"><TwoStepForm factor={data.totp[0]?.id ?? null} next={next} />{data.totp.length > 0 && <LostPhone />}<form action={signOut} className="mt-6"><Button variant="link">Sign in as someone else</Button></form></AuthCard>;
}
