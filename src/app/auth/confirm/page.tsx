import type { Metadata } from "next";
import { AuthCard } from "@/components/auth-card";
import { ConfirmForm } from "@/components/auth-forms";
import { Alert } from "@/components/ui/misc";

export const metadata: Metadata = { title: "Confirm" };
export default async function Confirm({ searchParams }: { searchParams: Promise<{ token_hash?: string | string[]; type?: string | string[] }> }) {
  const { token_hash: t, type } = await searchParams;
  if (typeof t !== "string" || (type !== "email" && type !== "recovery")) return <AuthCard title="Link not complete"><Alert tone="bad">Open the link again from the email.</Alert></AuthCard>;
  return <AuthCard title={type === "recovery" ? "Reset your password" : "Confirm your email"}><p className="mb-4">Press Continue to finish.</p><ConfirmForm token={t} type={type} /></AuthCard>;
}
