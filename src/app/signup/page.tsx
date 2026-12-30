import type { Metadata } from "next";
import Link from "next/link";
import { AuthCard } from "@/components/auth-card";
import { ResendForm, SignupForm } from "@/components/auth-forms";

export const metadata: Metadata = { title: "Create an account" };
export default function Signup() { return <AuthCard title="Create an account"><SignupForm /><p className="mt-4">Already have one? <Link className="text-brand underline" href="/login">Sign in</Link></p><ResendForm /></AuthCard>; }
