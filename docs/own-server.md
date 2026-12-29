# Moving to your own Postgres server

**Not built yet.** This is the plan. Supabase stays for development until this is done.

## What stays

All tables, rules, reports, attachments and company separation. The database tests already run on plain Postgres 16.

## What must be replaced

| Supabase does | On your server |
| --- | --- |
| Sign-up, passwords, two-step login, email links and login limits | A login system. This is the largest and most sensitive part |
| Tells the database who is signed in (`auth.uid()`, `auth.jwt()`) | Two small functions that read the user set at the start of each transaction |
| Passes calls to Postgres | A direct connection from the app. Every call must run as the limited `authenticated` role, never as the owner |
| Sends login emails | Your own email provider |

## Your server needs

- Postgres 16 or later, on a private network. The database port must never be open to the internet.
- Encrypted connections, an encrypted disk, and separate accounts for the app, migrations and backups.
- Backups every day plus continuous archiving, kept in another place, and a restore that has been tried.
- Security updates, monitoring, and a second server or a plan for when the first fails.
- A virus scanner for uploaded files.
- A decision on where it is. The data includes UK residents' and customers' personal data, so keeping it in the UK is simplest. Hosting or reading it from India needs a check of the UK rules on sending personal data abroad.

## Order of work

1. Put all Supabase code behind one small layer. Nothing changes for users.
2. Add the direct connection, and run every test against it.
3. Choose and build the login system.
4. Repeat every test on a copy of your real server, then have it security tested by someone independent.
5. Move before the first real customer joins. After that, passwords and two-step codes are harder to move.
