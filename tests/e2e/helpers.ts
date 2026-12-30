import { expect, test, type Browser, type Page } from "@playwright/test";
import { createHmac } from "node:crypto";

export const STAND_IN = "http://127.0.0.1:54421", PASS = "correct horse battery";
const problems: string[] = [];
/** Fails a test if any page logged an error. */
export const watch = () => test.afterEach(() => { expect(problems.splice(0)).toEqual([]); });
export async function open(browser: Browser) { const p = await (await browser.newContext()).newPage(); p.on("pageerror", (e) => problems.push(String(e))); p.on("console", (m) => { if (m.type() === "error" && !/status of (403|404|503)/.test(m.text())) problems.push(m.text()); }); return p; }
export function totp(secret: string) { const A = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567", bits = [...secret].map((c) => A.indexOf(c).toString(2).padStart(5, "0")).join(""), key = Buffer.from((bits.match(/.{8}/g) ?? []).map((x) => parseInt(x, 2))), n = Buffer.alloc(8); n.writeBigInt64BE(BigInt(Math.floor(Date.now() / 30000))); const h = createHmac("sha1", key).update(n).digest(), o = h[19]! & 15; return String((h.readUInt32BE(o) & 0x7fffffff) % 1e6).padStart(6, "0"); }
export async function link(to: string, type: string) { const all = (await (await fetch(`${STAND_IN}/_test/mail`)).json()) as { to: string; type: string; token_hash: string }[]; return `/auth/confirm?token_hash=${all.filter((m) => m.to === to && m.type === type).at(-1)!.token_hash}&type=${type}`; }
export const h1 = (p: Page, t: string | RegExp) => expect(p.locator("h1")).toHaveText(t), btn = (p: Page, n: string | RegExp) => p.getByRole("button", { name: n, exact: true });
export async function signUp(p: Page, name: string, email: string) {
  await p.goto("/signup"); await p.getByLabel("Your name").fill(name); await p.getByLabel("Email", { exact: true }).fill(email); await p.getByLabel("Password").fill(PASS); await p.getByRole("checkbox", { name: /I accept the terms/ }).check(); await btn(p, "Create account").click(); await expect(p.getByRole("status").filter({ hasText: "email" })).toContainText("Check your email");
  await p.goto(await link(email, "email")); await btn(p, "Continue").click(); await h1(p, "Two-step login"); await btn(p, "Set up two-step login").click(); const secret = await p.getByTestId("secret").innerText();
  await p.getByLabel("6-digit code").fill("000000"); await btn(p, "Verify").click(); await expect(p.getByRole("alert").first()).toContainText("not right"); await p.getByLabel("6-digit code").fill(totp(secret)); await btn(p, "Verify").click(); await h1(p, "Your sign-in"); await p.getByRole("link", { name: "Do this later" }).click(); await h1(p, "Welcome"); return secret;
}
export async function password(p: Page, email: string, pass = PASS) { await p.getByLabel("Email").fill(email); await p.getByLabel("Password").fill(pass); await btn(p, "Sign in").click(); }

