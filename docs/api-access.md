# The API for other software

Customers connect Power Automate, n8n or their own programs. The guide for them is the page `/developers`. This file is for whoever runs the service.

## How it works

1. A program sends its key to `/api/v1/...`. It has no login and no cookies.
2. `src/proxy.ts` limits floods, refuses plain http and writes a log line.
3. `src/app/api/v1/[...path]/route.ts` checks the shape of the request against `src/lib/api/spec.ts`.
4. It calls one database function, `gate.request`, as a visitor. That function checks the key, licence, limits and permission, then acts as the person who made the key, through the same `api` functions as the screens.

`src/lib/api/spec.ts` is the only description of the API. The server's checks, the guide, the playground and `/api/v1/openapi.json` all come from it. To add a request: add it there, in `private.api_run`, and in the permission list in `gate.request` with a new migration, then add tests. A unit test runs every example in the guide and compares the fields.

## Test and live

| | Test | Live |
| --- | --- | --- |
| Books | A test company, made with one button. Up to 3 for each organisation | The real company |
| Key | `lk_test_...` | `lk_live_...` |
| Licence | Not needed | Needed |
| Limits | 60 a minute, 1,000 a day | Set in the licence. 120 a minute and 10,000 a day unless you choose others |

A test company can never become live, or send email. This is separate from your own test copy of the whole app (START-HERE.md, Step 3).

## Give, change or end a licence

Your staff do this on the page `/staff`. To everyone else, that page doesn't exist. Staff see company names, licences and how much the API is used. They can't open a company or see anything in it.

A person must sign up first. Then add them in the Supabase SQL editor. There is no screen for this, so nobody can promote themselves.

```sql
select private.add_staff('person@your-company.com');
select private.remove_staff('person@your-company.com');
```

You can also change a licence in the SQL editor. The company's id is in the address of its pages, after `/c/`.

```sql
select private.set_api_licence('COMPANY-ID', '2027-12-31');                          -- usual limits
select private.set_api_licence('COMPANY-ID', '2027-12-31', 300, 50000, 'Order 12');  -- your own limits and a private note
select private.end_api_licence('COMPANY-ID');                                        -- live keys stop at once
```

Each change is in the company's activity log, with the name of the person who made it. The private note never shows there. The app doesn't take payment for a licence.

## Security

- A key has 244 random bits. Only its SHA-256 fingerprint is stored. It is shown once and never logged.
- Only an owner makes, replaces, stops or lists keys. A key lasts a year at most, and a company can have 10.
- A key can read, and add contacts, draft invoices, draft bills and files. It can't approve, post, pay, delete, file VAT or change access. There is no code for those, so no permission can switch them on.
- A key acts for the person who made it. If they lose a role, so does the key. If they leave, it stops.
- `gate` holds one function. It is the only thing in the database that a visitor without a login can call. Signed-in people can't call it.
- The limits for each key and company are counted in the database, so calling Supabase directly doesn't get round them.
- Every request that adds something needs an `Idempotency-Key`, so a retry can't add it twice.
- The request log holds the time, key, type of request, outcome and record id for 90 days. It holds no names, amounts, bodies or keys.
- The activity log shows the person and the key for everything a key adds.
- Browsers on other websites can't call the API. The playground refuses live keys.

If a key leaks: the owner presses Stop, then checks Requests and Activity for anything unexpected.

## Not included

- Webhooks (telling another system when something happens). Until then, ask with `updated_since`.
- Limiting a key to certain internet addresses.
- Payments, quotes, credit notes and reports.
- Changing or deleting a draft. A person does that in the app.
- Charging for licences.
