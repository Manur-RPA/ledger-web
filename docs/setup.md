# Setup

## On your computer

You need Node.js 22 or later, Git, Docker Desktop (running) and the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started).

1. Open a terminal in this folder and run `npm ci`.
2. Run `supabase start`. The first time downloads several files.
3. Run `supabase db reset` to create the tables.
4. Copy `.env.example` to `.env.local`. Run `supabase status` and copy in the API URL and the publishable (or anon) key. Set `SITE_URL=http://localhost:3000`.
5. Run `npm run dev` and open http://localhost:3000.

Local emails aren't sent. Open the local mail page that `supabase status` shows (Mailpit or Inbucket) to find the confirmation link.

Then run `supabase test db` for the database rules on real Supabase. For every other check, see [testing-strategy.md](testing-strategy.md).

## Check the real Supabase login

The login was tested with a stand-in, so do this once with real Supabase:

- [ ] Sign up, and confirm from the email
- [ ] Set up two-step login by scanning the QR code with a phone
- [ ] Make recovery codes, sign out, use one code after the password, and set up the phone again
- [ ] Sign out and in again: it asks for the code
- [ ] After entering only the password, opening `/companies` returns to the code screen
- [ ] Reset the password: it asks for the code before accepting a new password
- [ ] Invite a second account, accept, change its role and remove it

Moving to your own Postgres server later is planned in [own-server.md](own-server.md).

## Hosted project, for the pilot

Do this only when you decide to release. In the Supabase dashboard:

1. Choose a UK region (London) and a plan with daily backups.
2. **API settings:** add `api` and `gate` to the exposed schemas. Leave `private` out.
3. **Login settings:** require email confirmation, set the minimum password length to 12, turn on authenticator-app two-step login, and turn on leaked-password protection if your plan has it.
4. **Site URL:** set your app's address.
5. **Email templates:** copy `supabase/templates/confirm.html` and `recovery.html`. The default templates don't work with this app.
6. **Email sending:** connect Resend. See [email.md](email.md). The built-in one is for testing.
7. Apply the migrations with `supabase db push`, then restore a backup to a spare project once to prove that it works.
8. **Recovery codes:** make codes, sign out, sign in with your password, use one code, and set up the phone again. Do this on real Supabase before anyone relies on it.
9. **API for other software:** open `/developers` and send one request from the playground with a test key. To let a real company use the API, see [api-access.md](api-access.md).
