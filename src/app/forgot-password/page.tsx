import type { Metadata } from "next";
import { AuthCard } from "@/components/auth-card";
import { ForgotForm } from "@/components/auth-forms";

export const metadata: Metadata = { title: "Reset your password" };
export default function Forgot() { return <AuthCard title="Reset your password"><p className="mb-4">We&apos;ll email you a link.</p><ForgotForm /></AuthCard>; }
