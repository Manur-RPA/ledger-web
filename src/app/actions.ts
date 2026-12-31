"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { currentUser, requirePassword, requireTwoStep } from "@/lib/auth";
import { APP_NAME, TERMS_VERSION } from "@/lib/config";
import { emailReady, sendEmail } from "@/lib/email";
import { letter } from "@/lib/email-content";
import { env } from "@/lib/env";
import { forgive, guard } from "@/lib/guard";
import { dbFailure, unexpected, type Result } from "@/lib/errors";
import { safePath } from "@/lib/paths";
import { codeSchema, companySchema, emailSchema, keySchema, nameSchema, organisationSchema, passwordSchema, roleSchema } from "@/lib/schemas";
import { supabase } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => { const v = f.get(k); return typeof v === "string" ? v : ""; };
const firstIssue = (e: z.ZodError): Result => ({ ok: false, error: e.issues[0]?.message ?? "Check what you entered." });
const TOO_MANY = "Too many attempts. Wait a few minutes, then try again.";

/* ---------- login ---------- */
export async function signUp(f: FormData): Promise<Result> {
  const p = z.object({ name: nameSchema, email: emailSchema, password: passwordSchema }).safeParse({ name: str(f, "name"), email: str(f, "email"), password: str(f, "password") });
  if (!p.success) return firstIssue(p.error);
  if (f.get("terms") !== "on") return { ok: false, error: "Read and accept the terms and privacy policy to create an account." };
  const stop = await guard("sign-up", p.data.email); if (stop) return stop;
  const { data, error } = await (await supabase()).auth.signUp({ email: p.data.email, password: p.data.password, options: { data: { full_name: p.data.name, terms_version: TERMS_VERSION, terms_accepted_at: new Date().toISOString() }, emailRedirectTo: `${env().site}/auth/confirm` } });
  if (error?.code === "weak_password") return { ok: false, error: "Choose a stronger password." };
  if (error?.status === 429) return { ok: false, error: TOO_MANY };
  if (error && error.code !== "user_already_exists") return unexpected("sign-up", error.code ?? "unknown");
  // TEMPORARY FOR TESTING ONLY: when email confirmation is off in Supabase, sign straight in.
  if (data.session) redirect("/companies");
  // The same answer whether or not the address already has an account.
  return { ok: true, message: "Check your email for a link to confirm your address." };
}
export async function signIn(f: FormData): Promise<Result> {
  const p = z.object({ email: emailSchema, password: z.string().min(1, "Enter your password.") }).safeParse({ email: str(f, "email"), password: str(f, "password") });
  if (!p.success) return firstIssue(p.error);
  const stop = await guard("sign-in", p.data.email); if (stop) return stop;
  const { error } = await (await supabase()).auth.signInWithPassword(p.data);
  if (error?.status === 429) return { ok: false, error: TOO_MANY };
  if (error?.code === "email_not_confirmed") return { ok: false, error: "Confirm your email address first. Check your inbox for the link." };
  if (error?.code === "invalid_credentials") return { ok: false, error: "The email or password is not right." };
  if (error) return unexpected("sign-in", error.code ?? "unknown");
  forgive("sign-in", p.data.email);
  // TEMPORARY FOR TESTING ONLY: skip /two-step. Restore `/two-step?next=...` before real use.
  redirect(safePath(str(f, "next")));
}
/** Sends the confirmation link again. The answer never shows whether the address has an account. */
export async function resendConfirmation(f: FormData): Promise<Result> {
  const p = emailSchema.safeParse(str(f, "email")); if (!p.success) return firstIssue(p.error); const stop = await guard("reset", p.data); if (stop) return stop;
  const { error } = await (await supabase()).auth.resend({ type: "signup", email: p.data, options: { emailRedirectTo: `${env().site}/auth/confirm` } }); if (error?.status === 429) return { ok: false, error: TOO_MANY };
  return { ok: true, message: "If that address is waiting to be confirmed, we have sent a new link." };
}
export async function signOut() {
  await (await supabase()).auth.signOut({ scope: "local" });
  redirect("/login");
}
export async function sendReset(f: FormData): Promise<Result> {
  const p = emailSchema.safeParse(str(f, "email")); if (!p.success) return firstIssue(p.error);
  const stop = await guard("reset", p.data); if (stop) return stop;
  const { error } = await (await supabase()).auth.resetPasswordForEmail(p.data, { redirectTo: `${env().site}/auth/confirm` });
  if (error?.status === 429) return { ok: false, error: TOO_MANY };
  if (error) return unexpected("password-reset", error.code ?? "unknown");
  return { ok: true, message: "If that address has an account, we have sent it a link." };
}
/** Runs from a button, not when the link opens, because some mail systems open links to scan them. */
export async function confirmLink(f: FormData): Promise<Result> {
  const p = z.object({ token_hash: z.string().min(10).max(500), type: z.enum(["email", "recovery"]) }).safeParse({ token_hash: str(f, "token_hash"), type: str(f, "type") });
  if (!p.success) return { ok: false, error: "This link is not complete. Open it again from the email." };
  const { error } = await (await supabase()).auth.verifyOtp(p.data);
  if (error) return { ok: false, error: "This link has expired or was already used. Ask for a new one." };
  redirect(p.data.type === "recovery" ? "/reset-password" : "/two-step");
}
export async function resetPassword(f: FormData): Promise<Result> {
  await requirePassword("/reset-password");
  const p = passwordSchema.safeParse(str(f, "password")); if (!p.success) return firstIssue(p.error);
  const db = await supabase(), { error } = await db.auth.updateUser({ password: p.data });
  if (error?.code === "same_password") return { ok: false, error: "Choose a password you haven't used before." };
  if (error?.code === "weak_password") return { ok: false, error: "Choose a stronger password." };
  if (error) return unexpected("password-change", error.code ?? "unknown");
  await db.auth.signOut({ scope: "others" });
  // TEMPORARY FOR TESTING ONLY: skip /two-step. Restore `/two-step` before real use.
  redirect("/companies");
}
/** Starts authenticator set-up. Only for people who have not finished setting one up. */
export async function startTwoStep(): Promise<Result> {
  await requirePassword("/two-step");
  const db = await supabase(), { data, error } = await db.auth.mfa.listFactors();
  if (error) return unexpected("two-step", error.code ?? "unknown");
  if (data.totp.length) return { ok: false, error: "Two-step login is already set up. Reload the page." };
  for (const x of data.all) if (x.status === "unverified") await db.auth.mfa.unenroll({ factorId: x.id });
  const made = await db.auth.mfa.enroll({ factorType: "totp" });
  if (made.error) return unexpected("two-step", made.error.code ?? "unknown");
  return { ok: true, data: { factor: made.data.id, qr: made.data.totp.qr_code, secret: made.data.totp.secret } };
}
export async function verifyTwoStep(f: FormData): Promise<Result> {
  const user = await requirePassword("/two-step");
  const code = codeSchema.safeParse(str(f, "code")), factor = z.uuid().safeParse(str(f, "factor"));
  if (!code.success) return firstIssue(code.error); if (!factor.success) return { ok: false, error: "Reload the page and try again." };
  const stop = await guard("code", user.id); if (stop) return stop;
  const { error } = await (await supabase()).auth.mfa.challengeAndVerify({ factorId: factor.data, code: code.data });
  if (error?.status === 429) return { ok: false, error: TOO_MANY };
  if (error) return { ok: false, error: "That code is not right. Codes change every 30 seconds, so try the newest one." };
  const next = safePath(str(f, "next")); redirect(str(f, "fresh") ? `/account?next=${encodeURIComponent(next)}` : next);
}

/* ---------- companies ---------- */
const companyInput = (f: FormData) => companySchema.safeParse({
  name: str(f, "name"), address: str(f, "address"), email: str(f, "email"), vatRegistered: f.get("vatRegistered"), vatNumber: str(f, "vatNumber"), vatFeatures: f.getAll("vatFeatures"), yearStart: str(f, "yearStart"),
});
const companyArgs = (c: z.output<typeof companySchema>) => ({
  p_name: c.name, p_address: c.address, p_email: c.email, p_vat_registered: c.vatRegistered, p_vat_number: c.vatNumber, p_vat_features: c.vatFeatures, p_year_start_month: c.month, p_year_start_day: c.day,
});
const api = async () => (await supabase()).schema("api");

export async function createOrganisation(f: FormData): Promise<Result> {
  await requireTwoStep("/companies/new");
  const key = keySchema.safeParse(str(f, "key")), name = organisationSchema.safeParse(str(f, "name"));
  if (!key.success) return firstIssue(key.error); if (!name.success) return firstIssue(name.error);
  const { error } = await (await api()).rpc("create_organisation", { p_key: key.data, p_name: name.data });
  if (error) return dbFailure(error);
  revalidatePath("/companies/new"); return { ok: true };
}
export async function createCompany(f: FormData): Promise<Result> {
  await requireTwoStep("/companies/new");
  const key = keySchema.safeParse(str(f, "key")), org = z.uuid("Choose an organisation.").safeParse(str(f, "organisation")), c = companyInput(f);
  if (!key.success) return firstIssue(key.error); if (!org.success) return firstIssue(org.error); if (!c.success) return firstIssue(c.error);
  const { data, error } = await (await api()).rpc("create_company", { p_key: key.data, p_organisation: org.data, ...companyArgs(c.data) });
  if (error) return dbFailure(error);
  redirect(`/c/${z.uuid().parse(data)}/settings`);
}
export async function updateCompany(f: FormData): Promise<Result> {
  const id = z.uuid().safeParse(str(f, "company")), key = keySchema.safeParse(str(f, "key")), version = z.coerce.number().int().safeParse(str(f, "version")), c = companyInput(f);
  if (!id.success || !version.success) return { ok: false, error: "Reload the page and try again." }; if (!key.success) return firstIssue(key.error); if (!c.success) return firstIssue(c.error);
  await requireTwoStep(`/c/${id.data}/settings`);
  const { error } = await (await api()).rpc("update_company", { p_key: key.data, p_company: id.data, p_version: version.data, ...companyArgs(c.data), p_separate_approver: f.get("separateApprover") === "on" });
  if (error) return dbFailure(error);
  revalidatePath(`/c/${id.data}`, "layout"); return { ok: true, message: "Settings saved." };
}

/* ---------- people ---------- */
const memberInput = (f: FormData) => z.object({ key: keySchema, company: z.uuid(), user: z.uuid() }).safeParse({ key: str(f, "key"), company: str(f, "company"), user: str(f, "user") });

export async function inviteMember(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: z.uuid(), email: emailSchema, role: roleSchema }).safeParse({ key: str(f, "key"), company: str(f, "company"), email: str(f, "email"), role: str(f, "role") });
  if (!p.success) return firstIssue(p.error);
  await requireTwoStep(`/c/${p.data.company}/users`);
  const { data, error } = await (await api()).rpc("invite_member", { p_key: p.data.key, p_company: p.data.company, p_email: p.data.email, p_role: p.data.role });
  if (error) return dbFailure(error);
  const { token } = z.object({ token: z.string().optional() }).parse(data);
  revalidatePath(`/c/${p.data.company}/users`);
  if (!token) return { ok: false, error: "This invitation was already created, but its link can't be shown again. Invite the person again to get a new link." };
  // The token goes after #, so browsers never send it to a server or write it to a log.
  const link = `${env().site}/invite#${token}`; if (!emailReady()) return { ok: true, data: { link, email: p.data.email } };
  const co = await (await supabase()).from("companies").select("name").eq("id", p.data.company).maybeSingle(), name = String(co.data?.name ?? "a company");
  const sent = await sendEmail({ to: p.data.email, subject: `You're invited to ${name} on ${APP_NAME}`, key: p.data.key, ...letter({ heading: `Join ${name}`, intro: [`You have been invited to work on ${name} in ${APP_NAME}.`, "The link works once, for this email address only, for 7 days."], button: ["Accept the invitation", link], facts: [], company: { name: APP_NAME }, note: "If you weren't expecting this, you can ignore it." }) });
  return { ok: true, data: { link, email: p.data.email, emailed: sent.ok ? "yes" : "no" } };
}
export async function revokeInvitation(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, company: z.uuid(), invitation: z.uuid() }).safeParse({ key: str(f, "key"), company: str(f, "company"), invitation: str(f, "invitation") });
  if (!p.success) return firstIssue(p.error);
  const { error } = await (await api()).rpc("revoke_invitation", { p_key: p.data.key, p_invitation: p.data.invitation });
  if (error) return dbFailure(error);
  revalidatePath(`/c/${p.data.company}/users`); return { ok: true, message: "Invitation cancelled." };
}
export async function acceptInvitation(f: FormData): Promise<Result> {
  const p = z.object({ key: keySchema, token: z.string().min(1, "This invitation link is not complete. Open it again.").max(200) }).safeParse({ key: str(f, "key"), token: str(f, "token") });
  if (!p.success) return firstIssue(p.error);
  // TEMPORARY FOR TESTING ONLY: allow accepting invitations without two-step login.
  if (!(await currentUser())) return { ok: false, error: "Sign in first." };
  const { data, error } = await (await api()).rpc("accept_invitation", { p_key: p.data.key, p_token: p.data.token });
  if (error) return dbFailure(error);
  return { ok: true, data: { company: z.uuid().parse(data) } };
}
export async function changeRole(f: FormData): Promise<Result> {
  const p = memberInput(f), role = roleSchema.safeParse(str(f, "role"));
  if (!p.success) return firstIssue(p.error); if (!role.success) return firstIssue(role.error);
  const { error } = await (await api()).rpc("change_member_role", { p_key: p.data.key, p_company: p.data.company, p_user: p.data.user, p_role: role.data });
  if (error) return dbFailure(error);
  revalidatePath(`/c/${p.data.company}`, "layout"); return { ok: true, message: "Role changed." };
}
export async function removeMember(f: FormData): Promise<Result> {
  const p = memberInput(f); if (!p.success) return firstIssue(p.error);
  const { error } = await (await api()).rpc("remove_member", { p_key: p.data.key, p_company: p.data.company, p_user: p.data.user });
  if (error) return dbFailure(error);
  revalidatePath(`/c/${p.data.company}`, "layout"); return { ok: true, message: "Access removed." };
}
