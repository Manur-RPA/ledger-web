import Link from "next/link";
import { AuthCard } from "@/components/auth-card";

export default function NotFound() { return <AuthCard title="Page not found"><p>It may not exist, or you may not have access to it.</p><p className="mt-4"><Link className="text-brand underline" href="/companies">Go to your companies</Link></p></AuthCard>; }
