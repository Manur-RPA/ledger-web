# Security model

| Action | Owner | Accountant | Bookkeeper | Read-only |
| --- | --- | --- | --- | --- |
| View company and users | Yes | Yes | Yes | Yes |
| View activity | Yes | Yes | No | No |
| View accounts, journals and reports | Yes | Yes | Yes | Yes |
| Post, approve and reverse journals, change accounts and periods | Yes | Yes | No | No |
| Create documents, approve small ones, record and allocate payments | Yes | Yes | Yes | No |
| Approve large documents, void, refund, write off, reverse | Yes | Yes | No | No |
| Import statements, match, code and transfer | Yes | Yes | Yes | No |
| Write quotes, repeat invoices and bills, apply bank rules | Yes | Yes | Yes | No |
| Repeat journals, set bank rules | Yes | Yes | No | No |
| Finish or undo a reconciliation | Yes | Yes | No | No |
| Start, prepare, approve and file VAT returns, add VAT adjustments | Yes | Yes | No | No |
| Export the whole ledger | Yes | Yes | No | No |
| Set the approval limits | Yes | No | No | No |
| Change settings, invite, change roles, remove | Yes | No | No | No |

- A password alone gives access to no company data. Every database check needs the two-step mark in the login token.
- A company you can't open gives the same answer as one that doesn't exist.
- Nobody, including the service role, has permission to write to a table directly.
- Posted entries can't be changed by anyone through the app, and triggers also stop direct database edits.
- Functions run with a fixed search path, and visitors who aren't signed in can't call any.
- Changing a password needs the second step and signs out the person's other devices.
- Sign-up and password reset give the same answer whether or not an address has an account.
- Cookies are HTTP-only, same-site and, on HTTPS, secure. Pages have a content security policy, can't be framed and aren't cached.
- Supabase limits login attempts. The database limits invitations and organisations.

## Bank data

- No bank login, full account number or sort code has a field in the app.
- Statement files are read and thrown away. Only the chosen columns are stored.
- Card numbers (13 to 19 digits) in descriptions are cut to the last four digits before they are saved. Eight-digit account numbers can't be told apart from other references, so a bank that prints them in descriptions will have them stored.

## Downloads

- Each CSV uses the same database function as its page, so it has the same permissions. Files aren't stored or cached.
- Text that a spreadsheet could run as a formula gets a leading apostrophe. A customer name can't become a formula in someone's Excel.

## Attachments

- Files are kept in Postgres, so no separate file storage is needed and one backup covers everything.
- PDF, JPG, PNG, WebP, Excel, Word, CSV and text only, up to 10 MB each and 20 for each record. The first bytes must match the type, so a renamed program is refused. Web pages and SVG drawings are refused, because they can hold scripts.
- **Files aren't scanned for viruses.** Add a scanner on your server before customers upload files.
- A removed file is hidden, not destroyed. Deleting personal data for good needs an administrator and a written process.
- Uploads from another website are refused.
- Only an owner can change the payment details printed for customers.
