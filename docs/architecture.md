# Architecture

| Layer | Where | Does |
| --- | --- | --- |
| Screens | `src/app`, `src/components` | Collect input and show results |
| Server | `src/app/actions.ts`, `src/app/ledger-actions.ts`, `src/app/trade-actions.ts`, `src/app/bank-actions.ts`, `src/app/vat-actions.ts`, `src/app/list-actions.ts`, `src/lib` | Checks the session and input, calls one database function, turns errors into plain messages |
| Functions | `api` schema | One function for each action. Checks login, role and rules, then saves everything or nothing |
| Checks | `private` schema | Permission checks, audit and repeat protection. Not reachable through the API |
| Tables | `public` schema | Read-only to users, limited by row-level security |

`src/proxy.ts` keeps the login fresh and sets the content security policy. `src/lib/auth.ts` guards every page. Both are conveniences: the database checks everything again.

## Decisions

- **No service key.** The server always acts as the signed-in user, so a server fault can't expose another customer's data.
- **Audit by trigger.** A function can't forget to record a change, and changes made by hand are recorded too.
- **Roles read from tables, not the login token.** Removing someone takes effect on their next request.
- **An organisation owner sees only companies where they are a member.** Creating a company makes them its owner.
- **Invitations use a link** that the owner sends. The token sits after `#`, so it doesn't reach server logs. Only a hash is stored.
- **Email links open a page with a button**, because some mail systems open links to scan them.
- **Interface components** follow the shadcn/ui pattern but are written in this project.
- **Totals in the journal form are a preview.** The database works them out again before anything posts.
- **Two layers of ledger rules.** Functions give clear messages. Triggers and indexes stop the same mistakes if a function is wrong.

- **Live totals come from the server.** The invoice form asks `preview_document`, which is the same code that approves it.

- **One bank file reader.** `src/lib/csv.ts` runs in the browser for the preview and again on the server for the import, so the saved lines never depend on the preview.
