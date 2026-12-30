# Start here: continuing in Antigravity

The app is built. Antigravity's job is to run it on real Supabase, fix what your accountants find, and get it ready for release. It reads the rules in `AGENTS.md` by itself.

## Before you start

1. Install [Node.js 22 or later](https://nodejs.org), [Git](https://git-scm.com), [Google Chrome](https://www.google.com/chrome/) and [Docker Desktop](https://www.docker.com/products/docker-desktop/). Open Docker Desktop and leave it running.
2. Unzip this project into a normal folder, such as `Documents/ledger-web`. Avoid OneDrive and other synced folders.
3. In Antigravity, open that folder. Open the `ledger-web` folder itself, not the one above it.
4. In Antigravity's settings, choose **Request Review** for terminal commands, so it asks before it runs anything risky. Don't choose "Always proceed" or "Turbo".

Use a new conversation for each step. Paste one step, wait for its report, and move on only when you are happy.

If it wants to delete files, reset a database or put something online, and you didn't ask for that, say no.

## Step 1. Check that it works on your computer

```
Read AGENTS.md and START-HERE.md. Do Step 1 only.
Change no code. Check that Node, Git, Docker and Chrome are installed. Tell me what to install if one is missing.
Then run: npm ci, npm run scratch:start, npm run check.
Expect 2,406 database checks, 277 unit tests and 14 browser journeys to pass.
Show me the real results in a table. If anything fails, explain why and stop. Don't fix it yet.
```

## Step 2. Run it on real Supabase

This is the most important step. Until now the login was tested with a stand-in.

```
Do Step 2 only. Follow docs/setup.md, "On your computer".
Use the Supabase CLI on this computer only, not an online project. Run supabase start, supabase db reset and supabase test db.
If something fails only because real Supabase is different, show me the cause and a plan before you change anything. Fix the database with a new migration, never by editing an old one.
Then start the app and guide me through the login checklist in docs/setup.md, one item at a time. Include the recovery codes: make them, sign out, use one, and set up the phone again. I won't paste the codes here. I will do the clicking and type my own passwords.
Report what passed and what failed, and update docs/implementation-progress.md and docs/known-limitations.md.
```

## Step 2b. Turn on email

You need a Resend account and a domain that you own.

```
Do Step 2b only. Follow docs/email.md. Guide me one step at a time.
I will create the key and type it into .env.local myself. Never ask me to paste it here, and never print that file.
Then I will send myself an invoice, a reminder and an invitation. Report what arrived.
```

## Step 2c. Connect Power Automate or n8n

Do this after Step 2. They run on the internet, so they can't reach an app on your own computer. Try the playground now, and connect the real tool after Step 3.

```
Do Step 2c only. Follow docs/api-access.md. Change no code.
Start the app. Guide me to make a test company and a test key, and to send three requests from /developers/playground: get the company, add a draft bill, add a file to it.
I will copy the key myself. Never ask me to paste it here, and never print it.
Then check with me that the draft bill is in the app, that nothing was posted, and that pressing Stop makes the key fail at once.
```

## Step 3. Put a test copy online for the accountants

Invented data only. You need a Supabase account, a hosting account and an email provider, and these may cost money.

```
Do Step 3 only: a private test copy for my 2 accountants, with invented data.
First give me a plan and stop: which services, what each costs per month today, the UK region, and who can open it. Check current prices, don't guess.
After I say yes, guide me through "Hosted project, for the pilot" in docs/setup.md. I will create the accounts and type the keys myself.
Afterwards prove that: a stranger can't see any company, one company can't see another, two-step login works, and a backup can be restored.
```

## Step 4. Fix what the accountants find

Use this once for each problem.

```
Do Step 4 for this one problem:
- What I did:
- What the app showed:
- What I expected, and why:

Read docs/accounting-rules.md first. Tell me whether this is a mistake in the app, a missing feature, or a question for a UK VAT specialist.
Write a test that fails because of the problem. Show me the plan. After my yes, fix it, run npm run check, and report.
```

## Step 5. Move to your own Postgres server

Do this before the first real customer joins. Decide first where the server is: UK, India, or a cloud company.

```
Do Step 5, part 1 only. Read docs/own-server.md.
Put all Supabase code behind one small layer. Nothing may change for users. Every existing test must still pass.
Show me the plan first. Stop when part 1 is done. Don't choose or build a login system yet.
```

Then ask for parts 2, 3 and 4 in the same way, one at a time.

## Step 6. Before real customers

```
Do Step 6 only. Change no code.
Go through "Before anyone uses it for real" in docs/implementation-progress.md and every item in docs/known-limitations.md.
Make a table: item, done or not, proof, who must do it. Don't mark anything done without proof.
```

People must do four of these, not Antigravity: a UK VAT specialist checks the VAT rules, your accountants compare a real past quarter, an independent tester checks security, and you decide how returns reach HMRC.

## If it goes wrong

- **It starts rebuilding or redesigning:** stop it and paste `Stop. Read AGENTS.md. Undo only the changes you made in this conversation, show me the list first, and do only the step I asked for.`
- **It says "all tests pass" without showing results:** paste `Run npm run check now and show me the real output.`
- **"No throwaway Postgres":** open Docker Desktop, then run `npm run scratch:start`.
