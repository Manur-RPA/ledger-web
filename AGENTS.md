# Project rules

This is a finished, tested UK accounting app, not a starting point. Continue it. Don't rebuild it, restyle it, or swap its framework, database design or libraries.

The owner isn't a programmer. Explain in short, plain English, and say exactly what to click or type.

## How to work

- Do only the step the owner asked for, from `START-HERE.md`. Then stop and wait for a clear yes. Don't start the next step.
- Before a change, read the parts of `docs/` it touches. Start with `architecture.md`, `security-model.md`, `accounting-rules.md` and `testing-strategy.md`.
- Show a short plan first. Name the files and any new migration. Wait for approval before changing accounting, VAT, security or the database.
- Work in this order: migration, database tests, server, screens, browser tests.
- Commit after each approved piece of work, on a branch. Run `git status` first. Never rewrite history.
- Finish with a report: what changed, database changes, accounting rules touched, tests run with their real output, what isn't tested, limits, and what remains.
- If something fails, say so and show the message. Never describe a check as passed if you didn't run it.
- If an accounting or VAT treatment is unclear, stop and ask. Never invent a rule. A UK VAT specialist decides.
- Keep `docs/` true. Update it in the same change.

## Ask first, every time

Deploying, pushing, deleting files or data, resetting any database that isn't a test one, adding a service or library, changing a login setting, and anything that costs money.

## Database and money

- Postgres owns every financial and permission rule. The server validates input and calls one function in the `api` schema. Screens never decide a total or a permission.
- There is one posting engine. Nothing else writes journals. See `docs/posting-engine.md`.
- Posted records are never edited or deleted. Correct them with a reversal or a new entry.
- Nobody gets insert, update or delete on a table. All changes go through `api` functions.
- `gate.request` is the one function a visitor without a login can call, for programs with an API key. Never add another function to `gate`, and never let a key approve, post, pay, delete or change access. The API is described once, in `src/lib/api/spec.ts`. See `docs/api-access.md`.
- Every `api` function: `security definer`, `set search_path = ''`, calls `private.require_user()` and `private.require_role(...)`, takes an idempotency key, and locks the company row before it checks anything that two people could change at once.
- Every table: row-level security, an audit trigger, `company_id`, and foreign keys that include `company_id`.
- Refuse with `private.fail(code, message)`. The message is shown to users, so write it plainly.
- Money is whole pence in `bigint`. VAT rates are basis points. Never use floating point for money.
- Never edit a migration that exists. Add a new one.
- Supabase returns at most 1,000 rows and doesn't say so. Read long lists with `report()` or `getAccounts()`, which fetch every page.

## Look and words

- Follow `docs/design.md`. Three colours, each with one job. Marigold only for the next step. Use the tokens in `src/app/globals.css`, never a new colour.
- Movement must respect "reduce motion". No false urgency, invented reviews or numbers, or claims the app can't keep. Never say that HMRC recognises it.
- The legal pages are drafts. Don't remove the draft notice or fill the gaps with guesses. The owner and a solicitor decide.

## Tests

- Add every new function to the attack list in `supabase/tests/database/020_isolation.test.sql`. The tests fail if you don't.
- Never weaken, skip or delete a test to make it pass.
- `npm run check` runs everything. It needs Chrome and Docker, with `npm run scratch:start` run first.
- For each new rule, break it on purpose once and prove that a test catches it.

## Data and secrets

- Use invented data only: no real customers, residents, bank details or card numbers, even in tests or screenshots. Never open or copy the owner's real exports into this project.
- Never put keys, tokens or personal data in code, logs, chat or Git. Keys go in `.env.local`, typed by the owner. The app must not use a Supabase service key.
- Don't copy the name, look, wording or code of QuickBooks, VT or any other product.
- The app doesn't file VAT returns with HMRC. Never say that it does.
