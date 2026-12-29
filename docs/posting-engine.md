# Posting engine

`private.post_journal` is the only code that writes to the ledger. Every module must call it and never insert into `journals` or `journal_lines` themselves.

## Order of work

1. `private.lock_company` checks the role, locks the company row, and checks the role again.
2. `private.begin_request` returns the first result if the same request was already sent.
3. `check_date` refuses locked periods, periods in review (for bookkeepers), dates before the opening balances, and dates more than a year ahead.
4. `check_lines` refuses unbalanced journals, switched-off accounts and accounts that only the system may use.
5. The next number is taken inside the same transaction, so a failure leaves no gap.
6. The journal and its lines are saved. When the transaction ends, a trigger adds them up again.

## What the database itself guarantees

| Rule | Enforced by |
| --- | --- |
| Debits equal credits, at least two lines | Deferred trigger `must_balance` |
| No edits, deletes or truncation | Trigger `immutable` on both tables |
| No lines added later | Trigger `same_transaction` |
| One posting for each source document | Unique index `one_posting_per_source` |
| One reversal for each journal | Unique index `one_reversal` |
| Lines and accounts belong to the same company | Foreign keys that include `company_id` |

A database administrator can switch triggers off, so limit who has that access.

## Reversals

A reversal posts the same lines with debit and credit swapped and links to the original. It can't be dated before the original and can't itself be reversed. It works even if an account has since been switched off.

## Drafts and approval

`draft → submitted → posted`, or `submitted → rejected → draft`. A journal at or above `companies.journal_approval_limit` waits for approval. Every rule is checked when it is sent and again when it is approved.

## Entries posted by documents and payments

Each row has its own test in `100_documents.test.sql` or `110_payments.test.sql`.

| Transaction | Debit | Credit |
| --- | --- | --- |
| Sales invoice | Trade debtors | Income, VAT control |
| Sales credit note | Income, VAT control | Trade debtors |
| Customer payment, allocated | Bank | Trade debtors |
| Customer payment, not allocated | Bank | Customer advances |
| Allocate a customer advance | Customer advances | Trade debtors |
| Refund a customer advance | Customer advances | Bank |
| Refund a customer credit note | Trade debtors | Bank |
| Write-off | Bad debts | Trade debtors |
| Supplier bill | Expense or asset, VAT control | Trade creditors |
| Supplier credit | Trade creditors | Expense or asset, VAT control |
| Supplier payment, allocated | Trade creditors | Bank |
| Supplier payment, not allocated | Supplier prepayments | Bank |
| Allocate a supplier prepayment | Trade creditors | Supplier prepayments |
| Supplier refunds a prepayment | Bank | Supplier prepayments |
| Supplier refunds a credit note | Bank | Trade creditors |
| Expense | Expense or asset, VAT control | Bank |
| Opening invoice (others match) | Trade debtors | Opening balances |

- Allocating a credit note posts nothing, because both sides are already in the same account.
- Removing an allocation posts its opposite. Reversing a payment undoes its own journal and every later transfer.
- Documents are voided, payments are reversed and allocations are removed. None of their journals can be reversed directly.

## Allocation dates

An allocation takes effect on the latest of: the payment date, the document date, the day an earlier allocation of either one was removed, and the first day after the locked period. So old aged reports never change after a month is locked.

## VAT on journal lines

Income and cost lines carry the tax point, VAT code, side, net and VAT. Only documents can post them. A reversal negates them, and moves the tax point to the reversal date unless both have the same date. The VAT return is built from these columns.

## Entries posted from the bank page

| Transaction | Debit | Credit |
| --- | --- | --- |
| Expense or asset paid by bank | Expense or asset, VAT control | Bank |
| Income received | Bank | Income, VAT control |
| Refund of a cost | Bank | Expense, VAT control |
| Refund of a sale | Income, VAT control | Bank |
| Bank transfer | Receiving bank | Paying bank |
| Unidentified money in | Bank | Suspense |
| Unidentified money out | Suspense | Bank |
| VAT paid to HMRC | VAT control | Bank |

- Customer and supplier lines use the same code as the payment screens (`private.new_payment`).
- Matching a line to an entry that already exists posts nothing.
- Undoing a match reverses only what the match created. If the month is locked, the reversal is dated on the first open day.
- A transfer is posted once. Each account's statement line is matched to the same journal.

## VAT adjustments and closed VAT periods

| Transaction | Debit | Credit |
| --- | --- | --- |
| VAT missed on a sale | Account chosen | VAT control |
| VAT not reclaimed earlier | VAT control | Account chosen |
| Bad debt relief | VAT control | Bad debts |
| Bill unpaid for six months | Account chosen | VAT control |

- They post with source `vat_adjustment` and can only be undone from the VAT page.
- `private.post_journal` refuses any VAT dated in an approved return, whichever screen it comes from. "No VAT" lines there are posted without a VAT mark, so the return still matches its entries.
- A reversal dated after an approved return takes its tax point from the reversal date.
- Every action locks the company row first, so nothing can slip in while a return is approved.
