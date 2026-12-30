# Progress

| Phase | Status |
| --- | --- |
| 1. Foundation | Built and tested here. Waiting for a check on real Supabase, then approval |
| 2. Accounting engine | Built and tested here. Waiting for a check on real Supabase |
| 3. Sales and purchases | Built and tested here, except attachments, which came in Phase 6. Waiting for a check on real Supabase |
| 4. Banking | Built and tested here. Waiting for a check on real Supabase |
| 5. VAT and reporting | Built and tested here. Waiting for approval, a UK VAT specialist and a check on real Supabase |
| 6. Lists, imports and attachments | Built and tested here. Waiting for a check on real Supabase |
| 7. Quotes, repeating entries and bank rules | Built and tested here. Waiting for a check on real Supabase |
| 8. New look, website, email and stronger sign-in | Built and tested here. Waiting for approval, a real Resend account, a solicitor and a check on real Supabase |
| 9. API access | Built and tested here. Waiting for a check on real Supabase, Power Automate and n8n |
| 10. PDFs, moving in, recovery codes and licences | Built and tested here. Waiting for a check on real Supabase and Resend |
| 11. Green and white redesign | Built and tested here. Waiting for approval |

## Phase 1 results, 28 December 2026

| Check | Result |
| --- | --- |
| 8 migrations on an empty Postgres 16 database | Pass |
| Database rules | 187 of 187 pass |
| Unit tests and two people at once | 34 of 34 pass |
| Browser journeys, with a stand-in for Supabase login | 3 of 3 pass |
| Type check, linter, production build | Pass |
| 10 security rules broken on purpose | All 10 caught by the tests |
| Real Supabase login and settings | **Not tested** |

## Phase 2 results, 28 December 2026

These include the Phase 1 tests.

| Check | Result |
| --- | --- |
| 15 migrations on an empty Postgres 16 database | Pass |
| Database rules | 502 of 502 pass |
| Unit tests, simultaneous use, comparison with the reference engine, 20,000 journals | 72 of 72 pass |
| Browser journeys, with a stand-in for Supabase login | 4 of 4 pass |
| Type check, linter, production build | Pass |
| 24 ledger rules broken on purpose | All 24 caught by the tests |
| Real Supabase | **Not tested** |

## Phase 3 results, 28 December 2026

These include the Phase 1 and 2 tests.

| Check | Result |
| --- | --- |
| 22 migrations on an empty Postgres 16 database | Pass |
| Database rules | 867 of 867 pass |
| Unit tests, simultaneous use, comparison with the reference engine, 10,000 invoices | 87 of 87 pass |
| Browser journeys, with a stand-in for Supabase login | 5 of 5 pass |
| Type check, linter, production build | Pass |
| 36 Phase 3 rules broken on purpose | All 36 caught by the tests |
| Real Supabase | **Not tested** |

## Phase 4 results, 29 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 27 migrations on an empty Postgres 16 database | Pass |
| Database rules | 1,170 of 1,170 pass |
| Unit tests, simultaneous use, 48 random months of banking, 20,000 bank lines | 138 of 138 pass |
| Browser journeys, with a stand-in for Supabase login | 6 of 6 pass |
| Type check, linter, production build | Pass |
| 35 Phase 4 rules broken on purpose | All 35 caught by the tests |
| Real Supabase | **Not tested** |

## Phase 5 results, 29 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 32 migrations on an empty Postgres 16 database | Pass |
| The 5 new migrations on a Phase 4 database with 79 companies and 1,376 journals | Pass |
| Database rules | 1,481 of 1,481 pass |
| Unit tests, simultaneous use, comparison with the reference engine, 60,000 journals | 172 of 172 pass |
| Browser journeys, with a stand-in for Supabase login | 7 of 7 pass |
| Type check, linter, production build | Pass |
| 43 Phase 5 rules broken on purpose | 40 caught at first. Tests were added for the other 3, and all are now caught |
| Real Supabase | **Not tested** |
| Checked by a UK VAT specialist | **No** |

Problems found and fixed in this phase:

- Reports longer than 1,000 rows would have lost the rest without a warning on Supabase. They are now fetched in parts. This also affected earlier phases, for example aged debtors with over 1,000 customers.
- A late bank cost without VAT couldn't be recorded once the VAT return was approved. Now it can.

## Phase 6 results, 29 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 35 migrations on an empty Postgres 16 database | Pass |
| The 3 new migrations on a Phase 5 database with 130 companies and 22,304 journals | Pass |
| Database rules | 1,690 of 1,690 pass |
| Unit tests and simultaneous use | 212 of 212 pass |
| Browser journeys, with a stand-in for Supabase login | 8 of 8 pass |
| Type check, linter, production build | Pass |
| 29 Phase 6 rules broken on purpose | 28 caught at first. A test was added for the other, and all are now caught |
| A real QuickBooks export of 499 accounts and 249 products, in a throwaway database | All products found their account. None of that data is in this project |
| Real Supabase | **Not tested** |

Three older browser tests changed: the Accounts page is now called Chart of accounts, payment terms are now a list, and one test now waits for its page to load.

## Phase 7 results, 30 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 38 migrations on an empty Postgres 16 database | Pass |
| The 3 new migrations on a Phase 6 database with 332 companies and 102,989 journals | Pass. Every balance is the same before and after, and the structure matches a new install |
| Database rules | 1,983 of 1,983 pass |
| Unit tests and simultaneous use | 217 of 217 pass |
| Browser journeys, with a stand-in for Supabase login | 9 of 9 pass |
| Type check, linter, production build | Pass |
| 46 Phase 7 rules broken on purpose | 45 caught at first. A test was added for the other, and all are now caught |
| Bank rules: 1,500 lines and 200 rules, two people at once | Each line coded once. Every pair of calls took under 8 seconds |
| Real Supabase | **Not tested** |

No older test changed. Two companies made only for speed tests fail the books check in both phases, because those tests put rows straight into the tables.

## Phase 8 results, 30 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 39 migrations on an empty Postgres 16 database | Pass |
| Database rules | 2,036 of 2,036 pass |
| Unit tests and simultaneous use | 228 of 228 pass |
| Browser journeys, with stand-ins for Supabase login and Resend | 11 of 11 pass |
| Type check, linter, production build | Pass |
| 15 email and home page rules broken on purpose | All caught |
| Limits at their real settings | The 11th sign-in attempt and the 601st request in a minute were refused, others were still served, and faked addresses didn't help |
| Website pages on a phone, dead links, reduced movement | Pass |
| Real Supabase, real Resend | **Not tested** |

Tests from earlier phases changed in three ways: sign-up now ticks the terms, a company opens on Home instead of Invoices, and the Email box on sign-up is found by its exact name.

## Phase 9 results, 30 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 40 migrations on an empty Postgres 16 database | Pass |
| The new migration on a Phase 8 database with 347 companies and 104,498 journals | Pass. Every balance and document is the same before and after, and the structure matches a new install |
| Database rules | 2,268 of 2,268 pass |
| Unit tests and simultaneous use | 254 of 254 pass |
| Browser journeys, with stand-ins for Supabase login and Resend | 12 of 12 pass |
| Type check, linter, production build | Pass |
| 33 API rules broken on purpose | 32 caught at first. A test was added for the other, and all are now caught |
| Every example in the guide, run on a real database | Pass. The answers have exactly the fields that the guide shows |
| The same bill sent 10 times at once | One bill |
| 90 requests at once with a limit of 60 | 60 answered, 30 refused |
| A key in the server's log | None found |
| Real Supabase, real Power Automate, real n8n | **Not tested** |

## Phase 10 results, 30 December 2026

These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 41 migrations on an empty Postgres 16 database | Pass |
| The new migration on a Phase 9 database with 357 companies and 104,484 journals | Pass. Every balance and document is the same before and after, and the structure matches a new install |
| Database rules | 2,391 of 2,391 pass |
| Unit tests and simultaneous use | 277 of 277 pass |
| Browser journeys, with stand-ins for Supabase login and Resend | 14 of 14 pass |
| Type check, linter, production build | Pass |
| 30 Phase 10 rules broken on purpose | 29 caught at first. A test was added for the other, and all are now caught |
| Real Supabase, real Resend, a real customer list from QuickBooks | **Not tested** |

Older tests changed in two ways: sign-up now offers recovery codes, and the print button on a record is now called Print. The first full run found a print page that was 5 pixels too wide on a phone. It was fixed, and everything was run again.

One new package was added: `pdfkit`, which draws the PDFs. The font files in `src/fonts` are IBM Plex Sans, under the SIL Open Font Licence.

## Phase 11 results, 30 December 2026

A new look in green and white, in the style of a banking app. No accounting rule, posting, VAT or access rule was changed. These include the tests from every earlier phase.

| Check | Result |
| --- | --- |
| 42 migrations on an empty Postgres 16 database | Pass |
| The new migration on a Phase 10 database with 64 journals | Pass. Every record is the same before and after, and the structure matches a new install. It only adds one function that reads |
| Database rules | 2,406 of 2,406 pass |
| Unit tests and simultaneous use | 277 of 277 pass |
| Browser journeys, with stand-ins for Supabase login and Resend | 14 of 14 pass |
| Type check, linter, production build | Pass |
| 309 app pages opened with sample data | No errors. None is too wide at 1,280 px. One of each kind was also checked at 390 px |
| Text contrast, 23 pairs in light and 23 in dark | All pass WCAG AA. The lowest is 4.63 to 1 |
| 13 rules of the Home charts broken on purpose | 9 caught at first. Tests were added for three more. The last changes nothing, because a second check covers it |
| Real Supabase, real Resend, a check by a person who uses a screen reader | **Not tested** |

Changes to older tests:

- The playground's example is now called "Example answer", not "Answer". A test sometimes read the example before the real answer arrived.
- Each browser journey may take 180 seconds, not 90, because the tests wait for movement to finish before they click. No check was removed.
- The stand-in for Supabase login could drop a login made while another page was loading. This made one journey fail now and then. It was in the test tool, not the app. With the fix, 0 of 150 logins were lost, where 112 were before.

Two new packages: `lucide-react` (icons, ISC licence) and `@fontsource-variable/figtree` (headings, SIL Open Font Licence). `@fontsource-variable/archivo` was removed.

## Before anyone uses it for real

1. Have a solicitor check the terms, privacy policy, cookies and data processing pages. Fill in `OPERATOR` in `src/lib/config.ts`, set a price, then set `LAUNCHED` to true.
2. Run it on real Supabase and complete the login checks in `docs/setup.md`.
3. Have a UK VAT specialist answer the questions in `docs/accounting-rules.md`.
4. Have the accountants compare a real past quarter with the return they filed, using anonymised data.
5. Agree how returns reach HMRC.
6. Set up hosting, monitoring, a tested backup restore, an independent security test and a data-protection review.
