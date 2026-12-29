"use client";
import { AuthCard } from "@/components/auth-card";
import { Button } from "@/components/ui/button";

export default function ErrorPage({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) { return <AuthCard title="This page didn't load"><p>Try again.{error.digest ? ` If it happens again, quote reference ${error.digest}.` : ""}</p><Button className="mt-4" onClick={reset}>Try again</Button></AuthCard>; }
