# Known limitations

- **The checks haven't been run on Windows, and the throwaway Postgres in Docker hasn't been built yet.** The same checks passed on Linux with Postgres 16.
- **Real Supabase not tested yet.** The database rules ran on Postgres 16 with a small imitation of Supabase's login tables. `supabase/config.toml` sets Postgres 17, and that file has not been run through the Supabase CLI.
- **Lost phone.** There are no recovery codes. An administrator must remove the person's authenticator in the Supabase dashboard after checking who they are.
- **Email address changes** aren't available in the app.
- **Deleting a login** is blocked once the person has a profile, so history keeps its names. A data-protection process for removal requests is still needed.
- **Organisation screens** don't exist yet: an organisation can't be renamed and can have only one owner.
- **Logo upload** isn't included yet.
- **Sign-ins aren't in the app's activity log.** Supabase keeps its own login log.
- No independent security test, live hosting, monitoring or backup restore has been done.

## Ledger

- **Approval is off** until an owner sets a limit in Settings.
- If three people work on one journal, only the creator, the last editor and the sender are barred from approving it. The history shows everyone.
- The financial year start can't change after the first posting. Changing a year end needs a planned process.
- The database uses UTC for "today" when it checks that a period has ended, so in summer a period can be locked from 1am UK time.
- Reports download as CSV files, which open in Excel, or print to PDF from the browser. There are no .xlsx files.
- Foreign currency isn't built.
- Speed was tested with 20,000 journals in one company on a test computer, not on hosted Supabase.

## Sales and purchases

- An emailed invoice has every detail in the email itself. There is no PDF attached. To send a PDF, save one from the browser.
- **Not supported:** reverse charge, imports, Northern Ireland EU goods, domestic reverse charge for construction, flat rate and margin schemes. The app doesn't detect them, so don't enter such transactions.
- Prompt-payment discounts, stock and foreign currency aren't built.
- Payments have no approval limit. Refunds and write-offs are limited to owners and accountants.
- Choosing a contact from a list shows the first 500 by name.
- Customer statements can't be emailed from the app.
- Aged reports use the due date, not the invoice date.

## Banking

- **CSV files only.** Excel, PDF, OFX and QIF statements aren't read, and there are no live bank feeds.
- The CSV reader was tested with made-up files in common layouts, not with real exports from each UK bank.
- A file can have up to 5,000 rows and 2 MB.
- Without a bank rule, the app fills in the account used last time for the same description, and a person confirms it.
- The bank page can't record a refund to a customer or from a supplier. Record it on the credit note or payment, then match it.
- Matching a line shows the 200 closest free entries and the 100 latest unreviewed lines.
- Foreign currency accounts aren't supported.
- Suspense isn't cleared automatically. Move it with a journal once you know what it was.

## VAT and reports

- **The app doesn't file VAT returns.** It isn't connected to HMRC and isn't recognised Making Tax Digital software. File with software that is. HMRC doesn't accept retyping or copy and paste between two pieces of VAT software ([VAT Notice 700/22](https://www.gov.uk/government/publications/vat-notice-70022-making-tax-digital-for-vat/vat-notice-70022-making-tax-digital-for-vat), 3.2.1), so ask your VAT specialist how to link the downloaded file to filing software. A connection to HMRC is a separate project.
- **No VAT specialist has checked the return.** Don't file from it until one has answered the questions in `docs/accounting-rules.md`.
- These stop a return: partial exemption, cash accounting, flat rate and other schemes, reverse charge, imports and Northern Ireland EU goods. The app relies on the owner ticking them in Settings. Only exempt sales are found automatically.
- There are no payments on account, no final return on leaving VAT and no VAT groups.
- Credit notes not yet used against an invoice or bill aren't taken into account in the six-month list. Allocate them first.
- An approved return can't be reopened, even by us. If it is wrong, correct it on the next return.
- A profit and loss compares with one other period. There are no budgets, departments or cash flow statement.
- Very long reports are fetched 1,000 rows at a time. If someone posts at the same moment, run the report again.
- Speed was tested with 60,000 journals on a test computer, not on hosted Supabase.

## Lists and files

- Files aren't scanned for viruses, and can't be added to a bank line or a draft journal.
- Files make the database bigger. Allow for this in your server's disk space and backups.
- Payment terms count days. "End of the month" terms aren't built.
- Payment methods are recorded on payments, not on refunds or on payments made from a bank line.
- Products have no stock levels, categories or price lists.
- Imports read the QuickBooks lists for accounts and for products. Customers, suppliers, opening balances and past transactions aren't imported.
- Statements have no number, and can't show a logo.
- Pocket money accounts have no resident record behind them. With many residents, lists of accounts get long.

## Quotes, repeating entries and bank rules

- **Nothing runs by itself on a schedule.** When a repeating entry is due, a notice shows on the invoices, bills and journals pages, and a person presses a button to make the drafts. Running it at night would need a scheduler on the server.
- Quotes have no attachments and can't be part invoiced. Customers can't accept them online.
- Repeating entries can't be expenses, credit notes or payments. Prices don't go up by themselves.
- Bank rules look only at the description, direction, amount and account. They can't split a line, choose a customer or supplier, or make a transfer.
- A reversal that posts with its journal can be dated up to a year from now.

## Website, email and sign-in

- **TEMPORARY (testing only): two-step login and email verification are switched off.** Migration `supabase/migrations/20270602000001_temp_allow_password_only.sql` allows any signed-in user through `private.has_two_step()`, and the login/sign-up screens skip `/two-step` and go straight to `/companies` when Supabase issues a session. Existing security tests expecting two-step login will fail until this is reverted. Restore `aal2` in a new migration, restore the `/two-step` redirects in `src/lib/auth.ts` and `src/app/actions.ts`, show `ResendForm` in `src/app/signup/page.tsx`, and turn **Confirm email** back on in Supabase before real users or accountants use the app.
- **Resend hasn't been tested with a real key.** A stand-in was used.
- Reminders are sent by a person. Nothing goes out by itself.
- The app doesn't know if an email bounced. Look in Resend.
- **The legal pages are drafts** and have gaps. A solicitor must check them.
- The pricing page says that there is one plan, with no limit on people. Change it if that isn't what you decide. The app can't take payments.
- Sign-in limits are counted by each copy of the app. See `security-model.md`.
- There is no automatic sign-out after a quiet period. Supabase can do this on some plans: Authentication, Sessions.

## API for other software

- It has not been tried from real Power Automate or n8n, or through real Supabase.
- There are no webhooks, no limit by internet address, and no requests for payments, quotes, credit notes or reports.
- Staff give licences on `/staff`. The app doesn't charge for them.
- If two people save at the same moment, a sync that uses `updated_since` could miss one. Ask from a few minutes before the last run, as the guide says.
- The day limit counts for the whole company, so one busy key can use up the day for the others.
- The privacy policy and data processing pages don't mention API keys or the 90-day request log yet. Ask the solicitor to add them.

## PDFs, imports and recovery codes

- The PDF font has Latin, Greek and Cyrillic letters. For other letters, such as Hindi or Arabic, the app says that it can't make the PDF, and sends the email without one. Print and Save as PDF still works.
- PDFs aren't tagged for screen readers.
- Statements and bills have no PDF of their own. Print them instead.
- Imports read CSV files, not Excel files. They were tested with the column names that QuickBooks uses, not with a real export of your customers.
- An import adds. It never changes or deletes a contact that is already here, except to mark a supplier as a customer too.
- Payments, journals and customer advances in an unpaid list are left out and named, so a person can enter them.
- **Recovery codes are not tested on real Supabase.** They delete rows from Supabase's own tables, `auth.mfa_factors` and `auth.sessions`, in one function: `private.forget_phone`. Supabase is building its own recovery codes, but they were experimental and not open to projects on 30 December 2026. Change to them when they are ready.
- After a code is used, a device that was already signed in can keep working for up to an hour, until its pass runs out.
- Between using a code and setting up the new phone, the account is protected by its password alone. It still can't open any books.
