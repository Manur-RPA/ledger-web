import type { Metadata } from "next";
import { AuthCard } from "@/components/auth-card";
import { LoginForm } from "@/components/auth-forms";
import { safePath } from "@/lib/paths";

export const metadata: Metadata = { title: "Sign in" };
export default async function Login({ searchParams }: { searchParams: Promise<{ next?: string | string[] }> }) { return <AuthCard title="Sign in"><LoginForm next={safePath((await searchParams).next)} /></AuthCard>; }
