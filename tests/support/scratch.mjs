/* TEST ONLY. Runs the checks on a throwaway Postgres on this computer. Works on Windows, macOS and Linux.
 *   start          builds and starts the throwaway Postgres in Docker, on port 54329
 *   stop           stops it and removes its data
 *   reset <name>   rebuilds one test database from the migrations
 *   db             rebuilds, then runs the database rules (pgTAP)
 *   unit           rebuilds, then runs every unit test, including two people at once */
import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import pg from "pg";

const ROOT = fileURLToPath(new URL("../../", import.meta.url)), BOX = "ledger-scratch";
const ADMIN = process.env.ADMIN_DATABASE_URL ?? "postgres://postgres@127.0.0.1:54329/postgres";
if (!["127.0.0.1", "localhost"].includes(new URL(ADMIN).hostname)) stop("Refusing: this only runs on this computer.");
const at = (name) => { const u = new URL(ADMIN); u.pathname = `/${name}`; return u.href; };
const files = (dir, end) => readdirSync(ROOT + dir).filter((f) => f.endsWith(end)).sort().map((f) => `${dir}/${f}`);
function stop(message) { console.error(message); process.exit(1); }
function run(command, args, extra = {}) { const r = spawnSync(command, args, { cwd: ROOT, stdio: "inherit", ...extra }); if (r.error) stop(`${command} could not start: ${r.error.message}`); return r.status ?? 1; }
async function using(url, work) { const c = new pg.Client({ connectionString: url, options: "-c client_min_messages=warning" }); await c.connect(); try { return await work(c); } finally { await c.end(); } }
const read = (file) => readFileSync(ROOT + file, "utf8");

async function reset(name) {
  if (!/^ledger_[a-z0-9_]+$/.test(name ?? "")) stop("Give a test database name that starts with ledger_");
  try { await using(ADMIN, async (c) => { await c.query(`drop database if exists ${name} with (force)`); await c.query(`create database ${name}`); }); }
  catch (e) { stop(`No throwaway Postgres on ${new URL(ADMIN).host} (${e.code ?? e.message}). Start it with: npm run scratch:start`); }
  await using(at(name), async (c) => {
    await c.query(read("tests/support/supabase-shim.sql"));
    for (const f of files("supabase/migrations", ".sql")) { try { await c.query("begin"); await c.query(read(f)); await c.query("commit"); } catch (e) { stop(`failed: ${f}\n${e.message}`); } }
    await c.query("create schema if not exists extensions"); await c.query("create extension if not exists pgtap with schema extensions"); await c.query("grant usage on schema extensions to public");
  });
  console.log(`database ready: ${name}`);
}

async function db() {
  await reset("ledger_test"); let total = 0, bad = false;
  for (const f of files("supabase/tests/database", ".test.sql")) {
    const lines = []; let error = "";
    await using(at("ledger_test"), async (c) => {
      try { for (const r of [await c.query({ text: read(f), rowMode: "array" })].flat()) for (const row of r.rows ?? []) lines.push(...String(row[0] ?? "").split("\n")); } catch (e) { error = e.message; }
    });
    const ok = lines.filter((l) => l.startsWith("ok ")).length, no = lines.filter((l) => l.startsWith("not ok ")).length; total += ok;
    if (error || no || !ok || lines.some((l) => l.startsWith("# Looks like"))) { bad = true; console.log(`FAIL ${f} (${no} failed) ${error}`); console.log(lines.filter((l) => !l.startsWith("ok ")).slice(0, 60).join("\n")); }
    else console.log(`pass ${f} (${ok})`);
  }
  console.log(`${total} database checks passed${bad ? ", with failures above" : ""}`); return bad ? 1 : 0;
}

const [what, name] = process.argv.slice(2);
if (what === "start") {
  if (run("docker", ["build", "-t", BOX, "tests/support/postgres"])) process.exit(1);
  process.exit(run("docker", ["run", "--detach", "--rm", "--name", BOX, "-e", "POSTGRES_HOST_AUTH_METHOD=trust", "-p", "127.0.0.1:54329:5432", BOX]));
} else if (what === "stop") process.exit(run("docker", ["stop", BOX]));
else if (what === "reset") await reset(name);
else if (what === "db") process.exit(await db());
else if (what === "unit") { await reset("ledger_unit"); process.exit(run(process.execPath, ["node_modules/vitest/vitest.mjs", "run"], { env: { ...process.env, TEST_DATABASE_URL: at("ledger_unit") } })); }
else stop("Use one of: start, stop, reset <name>, db, unit");
