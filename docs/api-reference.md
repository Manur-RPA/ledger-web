# API reference

All functions are in the `api` schema and need a two-step login. `p_key` is a new UUID for each request. Sending the same key again returns the first result.

| Function | Who | Returns |
| --- | --- | --- |
| `update_profile(full_name)` | The user | Nothing |
| `create_organisation(key, name)` | Anyone signed in | Organisation id |
| `create_company(key, organisation, details…)` | Organisation owner | Company id |
| `update_company(key, company, version, details…)` | Company owner | New version |
| `invite_member(key, company, email, role)` | Company owner | Id, expiry and, once only, the token |
| `revoke_invitation(key, invitation)` | Company owner | Nothing |
| `accept_invitation(key, token)` | The invited, confirmed email address | Company id |
| `change_member_role(key, company, user, role)` | Company owner | Nothing |
| `remove_member(key, company, user)` | Company owner | Nothing |
| `list_audit_events(company, before, limit)` | Owner, accountant | Newest first, up to 200 |

## Ledger (Phase 2)

Amounts are whole pence. Lines are `[{"account_id", "debit", "credit", "description"}]`, up to 500. "Editors" are owners and accountants.

| Function | Who | Returns |
| --- | --- | --- |
| `create_account(key, company, code, name, subtype, parent, is_bank, tax_behaviour)` | Editors | Account id |
| `update_account(key, company, account, code, name, subtype, parent, tax_behaviour, active)` | Editors | Nothing |
| `delete_account(key, company, account)` | Editors | Nothing |
| `set_period_status(key, company, start, status, reason)` | Editors | Nothing |
| `save_journal_draft(key, company, draft, version, kind, date, description, lines, submit)` | Editors | Status, draft id, and journal id if posted |
| `approve_journal_draft(key, draft, version)` | Editors, normally not the preparer | Status, draft id, journal id |
| `reject_journal_draft(key, draft, version, reason)` | Editors | Nothing |
| `withdraw_journal_draft(key, draft, version)` | The preparer | Nothing |
| `delete_journal_draft(key, draft, version)` | Editors | Nothing |
| `reverse_journal(key, company, journal, date, reason)` | Editors | Status, draft id, and journal id if posted |
| `set_journal_approval_limit(key, company, version, limit)` | Owner | Nothing |
| `list_periods(company, year_containing)` | Members | 12 periods |
| `trial_balance(company, to)` | Members | Accounts with a balance |
| `general_ledger(company, from, to)` | Members | Opening, debits, credits, year end and closing for each account |
| `account_ledger(company, account, from, to, offset, limit)` | Members | Entries with a running balance |
| `list_journals(company, search, from, to, before, limit)` | Members | Newest first |
| `list_draft_history(draft)` | Members | Each step of one draft |

## Sales and purchases (Phase 3)

`side` is `sales` or `purchases`. `from_kind` is `payment` or `document` (a credit note). Allocations are `[{"document_id", "amount"}]`. "Staff" are owners, accountants and bookkeepers.

| Function | Who | Returns |
| --- | --- | --- |
| `save_contact(key, company, contact, version, details)` | Staff | Contact id |
| `delete_contact(key, company, contact)` | Editors | Nothing |
| `preview_document(company, type, details)` | Staff | Every amount, without saving |
| `save_document(key, company, document, version, type, details, submit, over_limit)` | Staff | Status and document id |
| `approve_document(key, document, version, over_limit)` | Editors, normally not the preparer | Status and document id |
| `reject_document(key, document, version, reason)` | Editors | Nothing |
| `withdraw_document(key, document, version)` | The preparer | Nothing |
| `delete_document(key, document, version)` | Staff, drafts only | Nothing |
| `void_document(key, document, version, date, reason)` | Editors | Nothing |
| `set_document_approval_limit(key, company, version, limit)` | Owner | Nothing |
| `record_payment(key, company, side, contact, bank, date, amount, reference, allocations)` | Staff | Payment id |
| `allocate(key, company, from_kind, from, allocations)` | Staff | Nothing |
| `remove_allocation(key, company, allocation)` | Staff | Nothing |
| `record_refund(key, company, from_kind, from, bank, date, amount, reference)` | Editors | Payment id |
| `write_off(key, company, document, date, amount, reason)` | Editors | Payment id |
| `reverse_payment(key, company, payment, date, reason)` | Editors | Nothing |
| `save_opening_item(key, company, type, contact, date, due, reference, amount)` | Editors | Item id |
| `list_vat_codes`, `list_contacts`, `list_documents`, `list_payments`, `list_open_items`, `list_allocations`, `list_document_history` | Members | Lists |
| `aged_balances(company, side, date)` | Members | One row for each contact |
| `control_check(company, date)` | Members | Ledger against documents. `difference` must be 0 |
| `opening_progress(company)` | Members | Old-system totals against items entered |

## Banking (Phase 4)

| Function | Who | Returns |
| --- | --- | --- |
| `import_bank_statement(key, company, account, file_name, file_hash, rows)` | Staff | Import id, lines added, left out and possibly repeated |
| `remove_bank_import(key, company, import, reason)` | Staff | Nothing |
| `match_bank_lines(key, company, account, lines, entries)` | Staff | Match id |
| `pay_from_bank(key, company, line, contact, allocations)` | Staff | Match id |
| `code_bank_line(key, company, line, splits)` | Staff | Match id |
| `transfer_from_bank(key, company, line, other)` | Staff | Match id |
| `record_transfer(key, company, from, to, date, amount, reference)` | Staff | Journal id |
| `undo_bank_match(key, company, match, reason)` | Staff | Nothing |
| `exclude_bank_lines(key, company, account, lines, reason)`, `restore_bank_line(key, company, line)` | Staff | Nothing |
| `finish_reconciliation(key, company, account, date, balance)` | Editors | Reconciliation id |
| `undo_reconciliation(key, company, reconciliation, reason)` | Editors | Nothing |
| `set_bank_details(key, company, account, last4)` | Editors | Nothing |
| `save_bank_opening_item(key, company, account, date, description, amount)`, `delete_bank_opening_item(key, company, item)` | Editors | Item id, or nothing |
| `list_bank_accounts`, `list_bank_lines`, `list_bank_entries`, `list_bank_match`, `list_bank_imports`, `last_bank_coding` | Members | Lists |
| `bank_position(company, account, date)`, `bank_outstanding(company, account, date)` | Members | The two halves of a reconciliation |

## VAT and financial statements (Phase 5)

| Function | Who | Returns |
| --- | --- | --- |
| `create_vat_return(key, company, start, end)` | Editors | Return id |
| `delete_vat_return`, `prepare_vat_return`, `reopen_vat_return`, `approve_vat_return` `(key, company, return, version)` | Editors | Nothing |
| `record_vat_filing(key, company, return, version, date, reference)` | Editors | Nothing |
| `add_vat_adjustment(key, company, kind, box, amount, date, account, document, error_period, discovered, reason)` | Editors | Adjustment id |
| `undo_vat_adjustment(key, company, adjustment, reason)` | Editors | Nothing |
| `vat_return_figures(company, return)` | Members | Live boxes, what stops the return and what to check |
| `vat_return_entries(company, return, box, offset, limit)` | Members | Entries. Box 0 is entries in no box |
| `vat_old_debts(company, date)` | Members | VAT due after six months unpaid |
| `vat_account(company)` | Members | The parts of the VAT control account |
| `profit_and_loss(company, from, to, from2, to2)`, `balance_sheet(company, date, date2)` | Members | Sections, totals and a comparison |
| `contact_statement(company, contact, side, from, to)` | Members | Entries with a running balance |
| `unused_credits(company, date)` | Members | Payments and credit notes not used |
| `check_books(company)` | Members | Each check, and whether it passed |
| `export_lines(company, from, to, after, limit)` | Editors | Ledger lines, by journal number |

Supabase returns at most 1,000 rows at a time without saying so. `report()` in `src/lib/ledger.ts` fetches the rest.

## Lists and files (Phase 6)

| Function | Who | Returns |
| --- | --- | --- |
| `save_payment_term(key, company, term, name, days, default, active)`, `save_payment_method(key, company, method, name, active)` | Editors | Id |
| `set_payment_details(key, company, version, text)` | Owners | New version |
| `save_item(key, company, item, version, details)` | Editors | Item id |
| `list_items(company, search, all, offset, limit)` | Members | Products and services |
| `import_accounts(key, company, rows, save)`, `import_items(key, company, rows, vat, save)` | Editors | What happens to each row. With `save` false, nothing is saved |
| `add_attachment(key, company, kind, record, name, type, data)` | Staff | Attachment id. `data` is base64 |
| `remove_attachment(key, company, attachment, reason)` | Editors, or the bookkeeper who added it | Nothing |
| `read_attachment(company, attachment)` | Members | Name, type and content |
| `neighbours(company, kind, record)` | Members | The previous and next record |
| `contact_ages(company, contact, side, date)` | Members | What is owed, by age |

`record_payment` also takes a payment method.

## Quotes, repeating entries and bank rules (Phase 7)

| Function | Who | Returns |
| --- | --- | --- |
| `save_quote(key, company, quote, version, details, send)` | Staff | Quote id |
| `set_quote_status(key, quote, version, status, note)` | Staff | Nothing |
| `quote_to_invoice(key, quote, version, date)` | Staff | Draft invoice id, and whether the total changed |
| `delete_quote(key, quote, version)` | Staff, drafts only | Nothing |
| `list_quotes(company, state, search, offset, limit)`, `list_quote_history(quote)` | Members | Lists |
| `save_repeat(key, company, repeat, version, kind, name, details, timing)` | Staff. Journals: editors | Id |
| `run_repeats(key, company, repeat)` | Staff. Journals: editors | How many drafts were made, problems, and whether more are due. Up to 100 a call |
| `skip_repeat`, `set_repeat_status`, `delete_repeat` | As above | Nothing |
| `list_repeats(company)`, `repeats_due(company)` | Members | A list, or a count |
| `save_bank_rule(key, company, rule, version, details)`, `move_bank_rule(key, company, rule, up)`, `delete_bank_rule(key, company, rule)` | Editors | Rule id, or nothing |
| `list_bank_rules(company)`, `preview_bank_rules(company, account)` | Members | Lists |
| `apply_bank_rules(key, company, account, import)` | Staff | Lines coded, left for a person, problems and still to do. Up to 300 a call. With `import` true, only rules marked to run after an import |

`save_journal_draft` also takes `reverse_on`.

## Imports, recovery codes and staff (Phase 10)

| Function | Who | What it does |
| --- | --- | --- |
| `import_contacts(key, company, side, rows, save)` | Editors | Checks or adds customers or suppliers |
| `import_opening_items(key, company, side, rows, save)` | Editors | Checks or posts unpaid invoices or bills, each through `save_opening_item` |
| `import_opening_balances(key, company, date, rows, save)` | Editors | Checks a trial balance, or makes a draft from it. Never posts |
| `make_recovery_codes(key)` | Anyone, with two-step login | Makes ten codes and stops the old ones |
| `recovery_codes_left()` | Anyone, with two-step login | How many still work |
| `use_recovery_code(code)` | Anyone who has given their password | Returns `ok`, `wrong` or `locked` |
| `staff_companies(search, offset, limit)` | Staff | Live companies and their licences |
| `staff_set_licence(...)`, `staff_end_licence(...)` | Staff | Gives, changes or ends a licence |

## API access (Phase 9)

| Function | Who | What it does |
| --- | --- | --- |
| `create_api_key(key, company, name, permissions, days)` | Owner | Makes a key and returns it once |
| `replace_api_key(key, company, id)` | Owner | Makes a new key with the same settings. The old one works for one more day |
| `stop_api_key(key, company, id)` | Owner | Stops a key at once |
| `list_api_keys(company)` | Owner | Keys and their state, never the key itself |
| `list_api_requests(company, failed, before, limit)` | Owner | The request log |
| `create_test_company(key, company)` | Owner | Makes a test company with invented data |
| `gate.request(token, op, id, input, idempotency, ref)` | A program with a key | Everything under `/api/v1`. See [api-access.md](api-access.md) |

## Email and Home (Phase 8)

| Function | Who | Returns |
| --- | --- | --- |
| `start_email(key, company, kind, record, to)` | Staff | Email id, after checking the record and the limits |
| `finish_email(key, company, email, sent, provider, problem)` | The person who started it, once | Nothing |
| `list_emails(company, record)` | Members | Newest first, up to 50 |
| `home(company)` | Members | Counts of what is waiting, and the set-up steps done |

## Error codes

A refusal has SQL state `P0001`, a message safe to show, and one of these codes in `details`:

`not_signed_in`, `two_step_required`, `not_allowed`, `not_found`, `invalid_input`, `limit_reached`, `request_reused`, `changed_elsewhere`, `last_owner`, `already_member`, `invitation_invalid`, `invitation_wrong_email`, `invitation_used`, `invitation_revoked`, `invitation_expired`, `invitation_closed`, `audit_immutable`, `already_imported`, `amounts_differ`, `bank_line_immutable`, `bank_match_immutable`, `bank_matched`, `bank_reconciled`, `lines_waiting`, `needs_approval`, `not_reconciled`, `nothing_to_import`, `reconciliation_immutable`, `allocation_immutable`, `contact_in_use`, `contact_inactive`, `contact_not_found`, `document_immutable`, `duplicate_reference`, `has_allocations`, `has_credit_notes`, `no_opening`, `not_vat_registered`, `opening_items_exist`, `over_allocated`, `over_credit_limit`, `over_credited`, `payment_immutable`, `account_controlled`, `account_in_use`, `account_inactive`, `account_not_found`, `already_posted`, `already_reversed`, `approvals_waiting`, `before_opening`, `cannot_reverse`, `duplicate_code`, `entries_before_opening`, `has_entries`, `journal_immutable`, `journal_unbalanced`, `needs_other_person`, `period_in_review`, `period_locked`, `period_not_ended`, `wrong_status`, `not_allowed_yet`, `changed_since`, `earlier_return`, `error_limit`, `exempt_sales`, `unsupported`, `vat_adjustment_immutable`, `vat_period_closed`, `vat_return_immutable`, `already_exists`, `attachment_immutable`, `file_refused`

Any other database error is logged as a code with a reference number. Its text is never shown or logged, because it can contain personal data.

## Home charts (Phase 11)

| Function | Who | What it does |
| --- | --- | --- |
| `home_trends(company)` | Everyone in the company | Six months of income and costs, the bank balance at the end of each of 13 weeks, and the change |
