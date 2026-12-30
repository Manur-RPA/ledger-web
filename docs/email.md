# Email with Resend

Two things send email, and each needs the Resend key in its own place.

| What | Sent by | Where the key goes |
| --- | --- | --- |
| Invoices, credit notes, quotes, reminders, invitations and the contact form | This app | `.env.local` on your computer, or the secret settings of your hosting |
| Confirm your address, and reset your password | Supabase | Supabase dashboard, SMTP settings |

Never paste the key into a chat, a document or the code.

## Set up

1. In [Resend](https://resend.com), add your domain and create the DNS records it shows you. Wait until it says Verified.
2. Create an API key that can only send, and only from that domain.
3. Type these into `.env.local`: `RESEND_API_KEY`, `EMAIL_FROM` (an address on that domain) and `SUPPORT_EMAIL` (where contact messages go). Restart the app.
4. For login emails, open your Supabase project, then Authentication, Emails, SMTP Settings. Turn on custom SMTP. Host `smtp.resend.com`, port `465`, username `resend`, password: the key. Then raise the hourly limit under Rate Limits to suit your number of users.
5. Send yourself an invoice, a password reset and an invitation. Check that they arrive and aren't in spam.

Local Supabase doesn't send login emails. It shows them on its own mail page.

## How it works

- The database decides first: the record must belong to the company and be approved, and the person must be allowed. Limits: 3 an hour to one address for one record, 60 an hour for one person, 200 a day for one company.
- The server then sends it. The same email can't go twice if a person presses the button again or the connection drops.
- The outcome is recorded on the record's page. "Sent" means Resend accepted it. It doesn't mean that it arrived or was read.
- The email has every detail of the invoice in it, and the PDF is attached. If the PDF can't be made, the email still goes and the app says so.
- Replies go to the company's own address from Settings.

If the settings are empty, the app says that email isn't set up and everything else still works.
