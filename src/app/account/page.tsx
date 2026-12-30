import type { Metadata } from "next";
import Link from "next/link";
import { z } from "zod";
import { RecoveryCodes } from "@/components/account-forms";
import { Page, TopBar } from "@/components/shell";
import { H1, H2 } from "@/components/ui/misc";
import { requireTwoStep } from "@/lib/auth";
import { APP_NAME } from "@/lib/config";
import { safePath } from "@/lib/paths";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Your sign-in" };
export default async function Account({ searchParams }: { searchParams: Promise<{ next?: string | string[] }> }) {
  const q = (await searchParams).next, next = q ? safePath(q) : undefined, user = await requireTwoStep("/account"), { data, error } = await (await supabase()).schema("api").rpc("recovery_codes_left"); if (error) throw new Error("Your sign-in settings could not be loaded."); const left = z.number().parse(data);
  return <><TopBar /><Page><H1>Your sign-in</H1><p className="text-soft">Signed in as {user.email}, with your password and your phone.</p>
    <H2>Recovery codes</H2><p className="mb-3 max-w-2xl">If you lose your phone, a recovery code lets you in with your password so you can set up a new one. Without a code, we have to check who you are by hand, and that takes time.</p>
    <RecoveryCodes left={left} next={next} app={APP_NAME} />
    <H2>Password</H2><p><Link className="text-brand underline" href="/forgot-password">Send a link to change your password</Link></p></Page></>;
}
