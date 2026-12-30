# Testing

`npm run check` runs everything, on Windows, macOS or Linux. Before it, run `npm run scratch:start`, which starts a throwaway Postgres in Docker. `npm run scratch:stop` removes it.

| Tests | Where | Run with |
| --- | --- | --- |
| Database rules (pgTAP) | `supabase/tests/database` | `npm run check:db`, and `supabase test db` on real Supabase |
| Two people at once | `tests/unit/concurrency.test.ts` | `npm run check:unit` |
| The ledger under pressure, against a reference engine, and with 20,000 journals | `tests/unit/ledger.test.ts` | As above |
| Sales and purchases under pressure, against the reference engine, and with 10,000 invoices | `tests/unit/trade.test.ts` | As above |
| Banking under pressure, a year of random statements, and 20,000 bank lines | `tests/unit/bank.test.ts` | As above |
| VAT returns with two people at once, and reports with 60,000 journals | `tests/unit/vat.test.ts` | As above |
| Comparison dates, CSV files and long reports | `tests/unit/reports.test.ts` | `npm test` |
| Attachments, terms and imports with two people at once | `tests/unit/lists.test.ts` | As above |
| Quotes, repeating entries and bank rules with two people at once, and 1,500 bank lines | `tests/unit/phase7.test.ts` | As above |
| Limits, log lines and what goes into an email | `tests/unit/site.test.ts` | `npm test` |
| Reading QuickBooks lists, and which files are allowed | `tests/unit/quickbooks.test.ts` | `npm test` |
| Reading bank files | `tests/unit/csv.test.ts` | `npm test` |
| Reading and showing money | `tests/unit/money.test.ts` | `npm test` |
| Input, links, errors and wording | `tests/unit/lib.test.ts` | `npm test` |
| Full journeys in Chrome | `tests/e2e` | `npm run test:e2e` |

`npm test` skips the "two people at once" tests unless `TEST_DATABASE_URL` points to a database on your computer. `npm run check:unit` rebuilds a throwaway database and sets it for you.

## The browser tests use a stand-in

`tests/support/fake-supabase.mjs` imitates Supabase's login and data services. Data requests run on real Postgres with the real migrations and the signed-in user's permissions. Login is imitated, so these tests don't prove that Supabase Auth is set up correctly. Follow the checklist in `docs/setup.md` for that.

They need Chrome and the throwaway Postgres on port 54329. Files in `tests/support` are for testing only.

## Structure tests

`010_structure.test.sql` and the last checks in `020_isolation.test.sql` cover tables and functions added later. They fail if a new table has no row-level security or audit trigger, or a new function isn't in the attack list.

## The reference engine

`tests/reference/engine.cjs` is the calculation engine from the browser test version. The ledger tests post random entries over four years, for years starting 1 January, 1 April and 6 April, and compare every balance to the penny.

For sales and purchases, three runs of 400 random invoices, bills, credits, payments, allocations and reversals are compared on every document, balance and VAT total. Seven quarterly VAT returns, the profit for each quarter and the balance sheets are compared too. One difference is on purpose: this app refuses a VAT adjustment on a minus line.

## Random banking

The test keeps its own record of what the bank did, separate from the books. Payments reach the books late, early, in groups, twice or not at all. Each month the statement must reconcile, the outstanding list must be exactly the difference, and a balance one penny out must be refused. It runs four different years.

## Breaking rules on purpose

Each rule is removed in turn to see that a test fails. Check the name of the failing test, not only that something failed: a broken test file fails every time and proves nothing.
