import { expect, test } from "@playwright/test";
import { btn, h1, link, open, PASS, password, signUp, STAND_IN, totp, watch } from "./helpers";

watch();

test("the whole foundation, with three people", async ({ browser }) => {
  const ann = await open(browser), bob = await open(browser), eve = await open(browser);
  await ann.goto("/companies"); await h1(ann, "Sign in"); // no access without a login

  await test.step("sign up, confirm, two-step, first company", async () => {
    await signUp(ann, "Ann Example", "ann@a.test"); await ann.getByLabel("Organisation name").fill("Example Accountants"); await btn(ann, "Continue").click(); await h1(ann, "New company");
    await ann.getByLabel("Company name").fill("Alpha Ltd"); await ann.getByLabel("VAT number").fill("123"); await btn(ann, "Create company").click(); await expect(ann.getByRole("alert").first()).toContainText("UK VAT number"); await expect(ann.getByLabel("Company name")).toHaveValue("Alpha Ltd");
    await ann.getByLabel("VAT number").fill("123 456 789"); await ann.getByLabel("Flat rate scheme").check(); await btn(ann, "Create company").click(); await h1(ann, "Company settings"); await expect(ann.getByLabel("VAT number")).toHaveValue("GB123456789"); await expect(ann.getByLabel("Flat rate scheme")).toBeChecked();
  });
  const base = new URL(ann.url()).pathname.replace(/\/settings$/, "");

  await test.step("change settings, and refuse an out-of-date form", async () => {
    const other = await ann.context().newPage(); await other.goto(`${base}/settings`); await ann.getByLabel("Company name").fill('Alpha <img src=x onerror="alert(1)">'); await btn(ann, "Save settings").click(); await expect(ann.getByRole("combobox", { name: "Company", exact: true })).toContainText("Alpha <img"); await other.getByLabel("Company name").fill("Stale"); await btn(other, "Save settings").click(); await expect(other.getByRole("alert").first()).toContainText("Someone else changed"); await other.close();
  });
  await test.step("invite, accept, and see only what the role allows", async () => {
    await signUp(bob, "Bob Example", "bob@a.test"); await signUp(eve, "Eve Example", "eve@e.test"); await ann.goto(`${base}/users`); await ann.getByLabel("Email", { exact: true }).fill("bob@a.test"); await ann.getByRole("combobox", { name: "Role", exact: true }).selectOption("bookkeeper"); await btn(ann, "Create invitation").click(); const url = await ann.getByTestId("invite-link").innerText(); expect(url).toMatch(/\/invite#[0-9a-f]{64}$/);
    await eve.goto(url); await expect(eve).toHaveURL(/\/invite$/); await btn(eve, "Accept invitation").click(); await expect(eve.getByRole("alert").first()).toContainText("different email address"); await eve.goto(`${base}/settings`); await h1(eve, "Page not found");
    await bob.goto(url); await btn(bob, "Accept invitation").click(); await h1(bob, "Home"); await bob.goto(`${base}/settings`); await expect(bob.getByText("Only an owner can change these")).toBeVisible(); await expect(bob.getByRole("link", { name: "Activity" })).toHaveCount(0); await bob.goto(`${base}/activity`); await h1(bob, "Page not found"); await bob.goto(`${base}/users`); await expect(bob.getByRole("cell", { name: "ann@a.test" })).toBeVisible(); await expect(btn(bob, "Create invitation")).toHaveCount(0);
    await bob.goto(url); await btn(bob, "Accept invitation").click(); await expect(bob.getByRole("alert").first()).toContainText("already been used");
  });
  await test.step("last owner stays; role changes and removal work at once", async () => {
    await ann.reload(); await ann.getByLabel("Role for Ann Example").selectOption("readonly"); await btn(ann, "Save role").first().click(); await expect(ann.getByRole("alert").first()).toContainText("at least one owner"); await ann.reload(); await ann.getByLabel("Role for Bob Example").selectOption("accountant"); await btn(ann, "Save role").nth(1).click();
    await expect(async () => { await bob.goto(`${base}/activity`); await h1(bob, "Activity"); }).toPass(); await expect(bob.getByText("Role: Bookkeeper → Accountant")).toBeVisible(); await expect(bob.getByText("Name: Alpha Ltd → Alpha <img")).toBeVisible();
    await btn(ann, "Remove access").nth(1).click(); await btn(ann, "Remove").click(); await expect(ann.getByRole("cell", { name: "bob@a.test" })).toHaveCount(0); await bob.goto(`${base}/users`); await h1(bob, "Page not found");
  });
  await test.step("cancel an invitation", async () => { await ann.reload(); await ann.getByLabel("Email", { exact: true }).fill("late@a.test"); await btn(ann, "Create invitation").click(); await expect(ann.getByRole("cell", { name: "late@a.test" })).toBeVisible(); await btn(ann, "Cancel").click(); await expect(ann.getByRole("cell", { name: "late@a.test" })).toHaveCount(0); });
  await test.step("a dropped connection and a second press save once", async () => {
    await ann.goto("/companies/new"); await ann.getByLabel("Company name").fill("Beta Ltd"); await ann.getByLabel("VAT registered").uncheck(); await fetch(`${STAND_IN}/_test/down`, { method: "POST", body: '{"requests":1}' }); await btn(ann, "Create company").click(); await expect(ann.getByRole("alert").first()).toContainText("went wrong"); await btn(ann, "Create company").click(); await h1(ann, "Company settings"); await ann.goto("/companies"); await expect(ann.getByRole("link", { name: /Beta Ltd/ })).toHaveCount(1);
  });
});

test("login rules", async ({ browser }) => {
  const p = await open(browser), secret = await signUp(p, "Dan Example", "dan@d.test"), q = await open(browser);
  await q.goto("/login"); await password(q, "dan@d.test", "wrong password 1"); await expect(q.getByRole("alert").first()).toContainText("not right"); await password(q, "nobody@d.test"); await expect(q.getByRole("alert").first()).toContainText("The email or password is not right");
  await q.goto("/login?next=https://evil.test"); await password(q, "dan@d.test"); await h1(q, "Two-step login"); for (const u of ["/companies", "/companies/new"]) { await q.goto(u); await h1(q, "Two-step login"); } // the password alone opens nothing
  await expect(q.getByTestId("secret")).toHaveCount(0); await expect(btn(q, "Set up two-step login")).toHaveCount(0); await q.getByLabel("6-digit code").fill(totp(secret)); await btn(q, "Verify").click(); await h1(q, "Welcome");

  await q.goto("/signup"); await q.getByLabel("Your name").fill("X"); await q.getByLabel("Email", { exact: true }).fill("dan@d.test"); await q.getByLabel("Password").fill(PASS); await q.getByRole("checkbox", { name: /I accept/ }).check(); await btn(q, "Create account").click(); await expect(q.getByRole("status").filter({ hasText: "email" })).toContainText("Check your email"); // does not reveal that the address exists

  const r = await open(browser); await r.goto("/forgot-password"); await r.getByLabel("Email").fill("dan@d.test"); await btn(r, "Send link").click(); await expect(r.getByRole("status")).toContainText("If that address"); const url = await link("dan@d.test", "recovery"); await r.goto(url); await btn(r, "Continue").click(); await h1(r, "Two-step login"); // a stolen mailbox is not enough
  await r.getByLabel("6-digit code").fill(totp(secret)); await btn(r, "Verify").click(); await h1(r, "Choose a new password"); await r.getByLabel("Password").fill("a brand new password"); await btn(r, "Save new password").click(); await h1(r, "Welcome");
  await r.goto(url); await btn(r, "Continue").click(); await expect(r.getByRole("alert").first()).toContainText("already used"); await p.goto("/companies"); await h1(p, "Sign in"); // other devices are signed out
  await password(p, "dan@d.test"); await expect(p.getByRole("alert").first()).toContainText("not right");
});

test("pages are private and fit the screen", async ({ browser, request }) => {
  const res = await request.get("/login"); expect(res.headers()["content-security-policy"]).toContain("frame-ancestors 'none'"); expect(res.headers()["cache-control"]).toContain("no-store"); expect(res.headers()["x-powered-by"]).toBeUndefined();
  const p = await open(browser); await signUp(p, "Fay Example", "fay@f.test"); const jar = await p.context().cookies(); expect(jar.filter((c) => c.name.startsWith("sb-")).every((c) => c.httpOnly && c.sameSite === "Lax")).toBe(true);
  await p.getByLabel("Organisation name").fill("Fay Co"); await btn(p, "Continue").click(); await p.getByLabel("Company name").fill("Gamma Ltd"); await p.getByLabel("VAT registered").uncheck(); await btn(p, "Create company").click(); await h1(p, "Company settings"); const base = new URL(p.url()).pathname.replace(/\/settings$/, "");
  for (const width of [1280, 390]) { await p.setViewportSize({ width, height: 860 }); for (const u of [`${base}/settings`, `${base}/users`, `${base}/activity`, "/companies", "/companies/new"]) { await p.goto(u); await expect(p.locator("h1")).toBeVisible(); expect(await p.evaluate(() => document.documentElement.scrollWidth - innerWidth), `${u} at ${width}`).toBeLessThanOrEqual(0); if (process.env.SHOTS) await p.screenshot({ path: `${process.env.SHOTS}/${width}-${u.split("/").pop()}.png` }); } }
});
