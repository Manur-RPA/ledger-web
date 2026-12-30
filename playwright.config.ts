import { defineConfig } from "@playwright/test";

/* Uses the stand-in in tests/support, a scratch database and a production build. See docs/testing-strategy.md. */
const env = { NEXT_PUBLIC_SUPABASE_URL: "http://127.0.0.1:54421", NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: "test-key-for-the-local-stand-in", SITE_URL: "http://localhost:3100", NEXT_TELEMETRY_DISABLED: "1", RESEND_API_KEY: "re_test_key_only", EMAIL_FROM: "billing@ledger.test", SUPPORT_EMAIL: "help@ledger.test", TEST_RESEND_URL: "http://127.0.0.1:54421/resend", TEST_LIMIT_SCALE: "100" };
export default defineConfig({
  testDir: "tests/e2e", workers: 1, timeout: 180_000, expect: { timeout: 10_000 }, reporter: "list",
  use: { baseURL: env.SITE_URL, channel: "chrome", trace: "retain-on-failure" },
  webServer: [
    { command: "node tests/support/scratch.mjs reset ledger_e2e && node tests/support/fake-supabase.mjs", url: "http://127.0.0.1:54421/", timeout: 60_000 },
    { command: "npm run build && npx next start -p 3100", url: `${env.SITE_URL}/login`, env, timeout: 180_000 },
  ],
});
