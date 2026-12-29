"use client";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { acceptInvitation, confirmLink, resetPassword, sendReset, signIn, signUp, startTwoStep, verifyTwoStep } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Alert } from "@/components/ui/misc";

const Go = ({ busy, children }: { busy: boolean; children: string }) => <Button disabled={busy} className="w-full">{busy ? "Please wait…" : children}</Button>;
const Email = () => <Input label="Email" name="email" type="email" autoComplete="email" required />;
const NewPassword = () => <Input label="Password" name="password" type="password" autoComplete="new-password" minLength={12} maxLength={72} required hint="At least 12 characters." />;

export const LoginForm = ({ next }: { next: string }) => (
  <ActionForm action={signIn} className="grid gap-4" hidden={{ next }}>{(busy) => <><Email /><Input label="Password" name="password" type="password" autoComplete="current-password" required /><Go busy={busy}>Sign in</Go><p className="flex justify-between"><Link className="text-brand underline" href="/signup">Create an account</Link><Link className="text-brand underline" href="/forgot-password">Forgot password?</Link></p></>}</ActionForm>
);
export const SignupForm = () => <ActionForm action={signUp} className="grid gap-4">{(busy) => <><Input label="Your name" name="name" autoComplete="name" maxLength={120} required /><Email /><NewPassword /><Go busy={busy}>Create account</Go></>}</ActionForm>;
export const ForgotForm = () => <ActionForm action={sendReset} className="grid gap-4">{(busy) => <><Email /><Go busy={busy}>Send link</Go></>}</ActionForm>;
export const ResetForm = () => <ActionForm action={resetPassword} className="grid gap-4">{(busy) => <><NewPassword /><Go busy={busy}>Save new password</Go></>}</ActionForm>;
export const ConfirmForm = ({ token, type }: { token: string; type: string }) => <ActionForm action={confirmLink} hidden={{ token_hash: token, type }}>{(busy) => <Go busy={busy}>Continue</Go>}</ActionForm>;

export function TwoStepForm({ factor: existing, next }: { factor: string | null; next: string }) {
  const [setup, setSetup] = useState<Record<string, string> | null>(null), factor = existing ?? setup?.factor;
  if (!factor) return <ActionForm action={startTwoStep} onDone={(r) => r.data && setSetup(r.data)}>{(busy) => <><p className="mb-4">Your accounts need a second step to stay safe. You need an authenticator app on your phone, such as Microsoft Authenticator or Google Authenticator.</p><Go busy={busy}>Set up two-step login</Go></>}</ActionForm>;
  return (
    <>
      {setup?.qr && <div className="mb-5"><p>1. Scan this with your authenticator app.</p><Image src={setup.qr} alt="QR code for your authenticator app" width={190} height={190} unoptimized className="my-3 rounded bg-white p-2" /><p className="text-sm text-soft">Can&apos;t scan it? Enter this key: <code className="break-all text-ink" data-testid="secret">{setup.secret}</code></p><p className="mt-3">2. Enter the 6-digit code it shows.</p></div>}
      <ActionForm action={verifyTwoStep} className="grid gap-4" hidden={{ factor, next }}>{(busy) => <><Input label="6-digit code" name="code" inputMode="numeric" autoComplete="one-time-code" maxLength={7} required autoFocus /><Go busy={busy}>Verify</Go></>}</ActionForm>
    </>
  );
}

const KEEP = "invite-token";
/** Reads the token from after the # and keeps it in this tab while the person signs in. */
export function InviteForm({ signedIn }: { signedIn: boolean }) {
  const router = useRouter(), [token, setToken] = useState<string | null>(null);
  useEffect(() => {
    const t = location.hash.slice(1); let kept = "";
    try { if (t) sessionStorage.setItem(KEEP, t); kept = sessionStorage.getItem(KEEP) ?? ""; } catch { /* Storage can be switched off. */ }
    if (t) history.replaceState(null, "", location.pathname);
    // eslint-disable-next-line react-hooks/set-state-in-effect -- the token exists only in the browser
    setToken(t || kept);
  }, []);
  if (token === null) return <p className="text-soft">Loading…</p>;
  if (!token) return <Alert tone="bad">This invitation link is not complete. Open the full link again.</Alert>;
  if (!signedIn) return <><p className="mb-4">Sign in with the email address the invitation was sent to. If you don&apos;t have an account, create one, then open this link again.</p><div className="grid gap-3"><Button asChild><Link href="/login?next=/invite">Sign in</Link></Button><Button asChild variant="outline"><Link href="/signup">Create an account</Link></Button></div></>;
  return <ActionForm action={acceptInvitation} hidden={{ token }} onDone={(r) => { try { sessionStorage.removeItem(KEEP); } catch { /* As above. */ } router.replace(`/c/${r.data?.company}`); }}>{(busy) => <><p className="mb-4">Accept to open the company you were invited to.</p><Go busy={busy}>Accept invitation</Go></>}</ActionForm>;
}
