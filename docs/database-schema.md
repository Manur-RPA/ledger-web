# Database schema

| Table | Holds | Notes |
| --- | --- | --- |
| `profiles` | Name and email of each login | Kept in step with `auth.users` by a trigger |
| `organisations` | The paying customer | Up to 5 per person who creates them |
| `organisation_members` | Owner or member | People join when they accept a company invitation |
| `companies` | Name, address, VAT details, year start, approval setting | `version` stops an out-of-date form overwriting newer settings |
| `company_members` | One role per person per company | At least one owner always remains |
| `invitations` | Email, role, token hash, expiry | One open invitation per address per company, 7 days, 50 a day |
| `audit_log` | Who, when, action, old and new values, reason, request | Add-only. No edits, deletes or truncation |
| `private.idempotency_records` | One row per request | A repeat returns the first result |

Migrations are in `supabase/migrations` and run in name order.

## Ledger (Phase 2)

| Table | Holds | Notes |
| --- | --- | --- |
| `accounts` | The chart of accounts | A starter chart is added to each new company. `system_key` marks accounts the system needs |
| `accounting_periods` | Months and their status | Created when first used |
| `journals` | Number, date, source, total, who prepared and posted | Can't be changed |
| `journal_lines` | Account, debit or credit, note, contact, VAT details | Can't be changed. Only documents fill the VAT columns |
| `journal_drafts` | Unposted journals and their approval | A posted draft links to its journal |
| `opening_balances` | Customer and supplier totals from the old system | Compared with the items entered |
| `private.number_sequences` | The last journal number | One row per company |

There is no table of account mappings. `accounts.subtype` and `system_key` do that job.

## Sales and purchases (Phase 3)

| Table | Holds | Notes |
| --- | --- | --- |
| `contacts` | Customers and suppliers | One contact can be both |
| `documents` | Invoices, bills, credit notes and expenses | Can't be changed after approval, only voided |
| `payments` | Payments, refunds and write-offs | Can't be changed, only reversed |
| `allocations` | What settles what | Can't be changed, only removed |
| `private.vat_codes` | VAT rates and their dates | Changed only by a migration |

No balance is stored. `private.open_items` works out what is unpaid on any date, and every list and report uses it. Document lines are kept as JSON in `documents.lines`, because the ledger holds its own copy of every amount.

## Banking (Phase 4)

| Table | Holds | Notes |
| --- | --- | --- |
| `bank_imports` | One row for each statement file | A fingerprint of the file stops it being imported twice. The file isn't stored |
| `bank_lines` | Statement lines | Only the status can change |
| `bank_matches`, `bank_match_lines`, `bank_match_entries` | What each line was matched to | Unique indexes stop anything being used twice. Undone matches stay on record |
| `bank_opening_items` | Payments not cleared when the company moved here | |
| `bank_reconciliations` | Finished reconciliations and their outstanding items | Can't be changed, only undone |

`accounts.bank_last4` holds the last four digits of the account number.

## VAT (Phase 5)

| Table | Holds | Notes |
| --- | --- | --- |
| `vat_returns` | Each VAT period, its nine boxes, who prepared and approved it, and the filing | `fingerprint` shows if any entry changed. An approved return can only gain its filing details |
| `vat_adjustments` | VAT that no document can record | Can't be changed, only undone |

Financial statements have no tables. They are added up from journal lines each time.

## Lists and files (Phase 6)

| Table | Holds | Notes |
| --- | --- | --- |
| `payment_terms` | Names and days for the due date | One default for each company |
| `payment_methods` | How payments are made | `payments.method_id` points here |
| `items` | Products and services | |
| `attachments` | File name, type, size, fingerprint and record | Can only be removed, with a reason |
| `private.attachment_content` | The files | Nobody can read it directly. `read_attachment` checks access first |

`companies.payment_details` is printed on invoices and statements.

## Quotes, repeating entries and bank rules (Phase 7)

| Table | Holds | Notes |
| --- | --- | --- |
| `quotes` | Quotes and the customer's answer | Never linked to a journal. `invoice_id` is the one invoice made from it |
| `repeats` | What repeats, how often and the next date | `details` has no dates or amounts worked out by the database |
| `repeat_runs` | Each date dealt with, and the draft it made | Unique on entry and date, so a date can't be made twice |
| `bank_rules` | Words to look for and the account to use | Tried in order of `position` |

`journal_drafts.reverse_on` is the date of a journal's own reversal. `bank_matches.rule_id` is the rule that coded a line.

## Email (Phase 8)

`email_log` has one row for each email to a customer: which record, which address, who sent it and whether Resend accepted it. The message isn't kept.

## API access (Phase 9)

`companies.environment` is live or test and never changes. `api_licences` says who may use the live API and how much. `api_keys` holds the fingerprint, permissions and expiry of each key. In `private`: `api_key_use` and `api_days` count requests, and `api_requests` is the 90-day log.

## Phase 10

In `private`: `recovery_codes` (fingerprints only), `recovery_tries` (wrong tries) and `staff`.

## Phase 11

No new tables. `api.home_trends` works out the figures behind the charts on Home. It reads the same journal lines as the profit and loss and the Banking page.
