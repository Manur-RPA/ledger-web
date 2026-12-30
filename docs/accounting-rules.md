# Accounting rules

## In force since Phase 2

- Money is whole pence. Every report is added up from journal lines, never from a stored balance.
- **Year end is automatic.** Income and expenses count from the start of the financial year. Earlier profit shows in retained earnings (3100). No closing journal is posted, so an old year can be corrected without redoing it.
- The financial year start can't change after the first posting.
- **Periods** are months counted from the year start, so a 6 April year has periods from the 6th to the 5th.
- Locking a period locks every earlier one. Only the latest locked period can be unlocked, and it needs a reason. A period can't be locked before it ends or while journals dated in it wait for approval.
- **Opening balances** are the full trial balance from the old system and must balance. They are dated on the last day before the company starts here. Only one set can be live.
- Opening totals for trade debtors, trade creditors, customer advances and supplier prepayments are held in the opening balances account (3900) and recorded separately. Entering the unpaid items brings 3900 to zero.
- Trade debtors, trade creditors, customer advances and supplier prepayments can't be used in manual journals. The suspense and VAT control accounts can.
- An account with entries can't be deleted or change type. A balance sheet account must be at zero before it is switched off.
- Owners and accountants post journals. Bookkeepers and read-only users can see them.
- By default, the person who created, last changed or sent a journal can't approve it. An owner can turn this off in Settings.

## Sales and purchases (Phase 3)

- A line is quantity x price, less the line and document discounts, rounded once to the nearest penny. VAT is then rounded to the nearest penny on each line, which [VAT Notice 700](https://www.gov.uk/guidance/vat-guide-notice-700), paragraph 17.5 allows.
- Rates are dated: 20% and 5% from 4 January 2011. An earlier tax point is refused.
- Purchase VAT can be adjusted by up to £1.00 to match a supplier's rounding.
- A credit note linked to an invoice can't exceed what is left of its total or its VAT.
- Sales use income accounts. Purchases use cost or asset accounts. Control and bank accounts are refused.
- The same supplier can't have two bills with the same reference.
- Going over a credit limit needs an owner or accountant.
- A printed invoice shows the names, addresses and VAT number from the day it was approved.
- Unpaid items from the old system carry no VAT, because that system reported it. They use their own OB- numbers, so invoice numbers stay in sequence.
- Bookkeepers can prepare and approve documents below the limit, record payments and allocate. Owners and accountants also void, refund, write off and reverse.
- VAT registration can't be switched off once VAT is recorded.

## Banking (Phase 4)

- One bank line can match several entries, or several lines one entry, but never several to several. The totals must be equal to the penny.
- A line or an entry can only be in one match at a time.
- **Bounced payments:** reverse the payment on the date it bounced. The original stays matched, and the reversal matches the second bank line. A matched payment can't be reversed on its own date, because it did reach the bank.
- Lines on or before the opening balance date, or inside a finished reconciliation, are left out of an import and counted.
- Lines coded straight to an account can't go over the document or journal approval limit. Suspense is the exception, so unknown money can always be recorded.
- **Reconciling:** books balance, less outstanding items, must equal the statement balance exactly. Nothing can be left for review up to that date.
- Payments that were in the old books but hadn't reached the bank are entered under Statements, so the first statement can reconcile.
- A finished reconciliation keeps its figures and its list of outstanding items. Only the latest can be undone, with a reason, and it stays in the history.
- An entry posted later into a reconciled month isn't blocked. It shows as outstanding on the next reconciliation.
- Suggestions appear only when there is exactly one possibility for that exact amount. Nothing is matched without a click.

## VAT returns (Phase 5)

The return is worked out from ledger lines that carry VAT, by tax point, plus adjustments.

| Box | Holds |
| --- | --- |
| 1 | VAT on sales, less credit notes, plus box 1 adjustments |
| 2, 8, 9 | Always zero. They are only for Northern Ireland trade with the EU, which stops a return here |
| 3 | Box 1 + box 2 |
| 4 | VAT on purchases, less supplier credits, plus box 4 adjustments |
| 5 | The difference between boxes 3 and 4, never negative |
| 6, 7 | Sales and purchases without VAT, in whole pounds with the pence dropped. "No VAT" lines are left out |

- **Steps:** open, prepared, approved, then recorded as filed. Preparing fixes the figures. If any entry changes afterwards, even one that changes no box, the return must be reopened and prepared again.
- The person who prepared a return can't approve it, unless an owner turned that rule off.
- **Periods** follow on from each other, so no day is missed or counted twice. Each is a year at most. Returns are approved in order.
- **A return is stopped by:** no VAT registration, a VAT scheme the app doesn't support, exempt sales in the period, a period that hasn't ended, an earlier return not approved, documents waiting for approval, or corrections over HMRC's limit.
- **A person is asked to check:** drafts, unreviewed bank lines, "No VAT" sales, money in suspense, bills unpaid for six months, corrections, and VAT dated before the first return.
- **After approval** the figures can't change. No VAT can be dated in the period, and its months can't be unlocked (decision 6). Costs without VAT can still be recorded there through the bank page or a journal.
- A bill that arrives late takes a later tax point, so its VAT goes on the next return.
- Cancelling something from an approved return takes its VAT out of a later return and counts as a correction.

### Adjustments

| Type | Changes | Posts |
| --- | --- | --- |
| Error on an earlier return | Box 1 or 4 | VAT control and the account chosen |
| Bad debt relief | Box 4, up | Debit VAT control, credit bad debts |
| Bill unpaid for six months | Box 4, down. Up again once paid | VAT control and the account chosen |
| Other VAT | Box 1 or 4 | VAT control and the account chosen |
| Reported separately | Box 1 or 4 | Nothing |
| Value only | Box 6 or 7 | Nothing |

- **Error limit:** £10,000, or 1% of box 6 up to £50,000, whichever is greater ([VAT Notice 700/45](https://www.gov.uk/guidance/how-to-correct-vat-errors-and-make-adjustments-or-claims-vat-notice-70045)). The limit applies to all corrections in the return added together. The app can't tell whether an error was deliberate, so it says that those must be reported separately. It also doesn't check the four-year limit.
- An error keeps the period it was in, the date it was found and the reason.
- **Six months** run from the later of the tax point and the due date ([VAT Notice 700/18](https://www.gov.uk/guidance/relief-from-vat-on-bad-debts-notice-70018)). The VAT is the share of the invoice that is written off or unpaid. Only VAT already on an approved return counts. Relief ends after four years and six months.
- Nothing is claimed or repaid until an owner or accountant adds it.

## Financial statements (Phase 5)

- Profit and loss: income, less cost of sales, is gross profit. Add other income and take off running costs and other costs for net profit.
- Balance sheet: earlier years' profit is in retained earnings, and this year's is its own line, so it always balances without a closing journal.
- Statements for customers and suppliers come from the ledger. Using an advance changes nothing owed, so it isn't listed.
- These are management accounts. They aren't in the statutory format for Companies House.

## Lists, pocket money and imports (Phase 6)

- **Due date:** the date typed, or the terms chosen on the invoice, or the customer's own terms. A document keeps its due date when a term changes later.
- **Products and services** fill in a line. The line keeps its own copy, so changing a price never changes an old document.
- **Money held for someone else**, such as a resident's pocket money, is a liability. Invoices and bills can use liability accounts, always with "No VAT". These lines leave no mark on the VAT return, because they are neither a sale nor a cost.

| Pocket money | Debit | Credit |
| --- | --- | --- |
| Charged to the family on an invoice | Trade debtors | The resident's account |
| Spent for the resident on a bill | The resident's account | Trade creditors |

- **Importing accounts** adds new ones and never changes existing ones. Trade debtors, trade creditors, VAT, retained earnings and bad debts join this app's own accounts, because the ledger needs exactly one of each. Accounts without a usable number get the next free one. Balances aren't imported.
- The type comes from the file. If the old system filed a long-term loan under current liabilities, it stays there until an accountant changes it. An account's type can't change after it is used.

## Choices waiting for your accountants

The app follows the recommendations in "Backend architecture assessment and Phase 1 plan". **Nobody qualified has confirmed them yet.** Changing one after real data exists needs a planned correction.

- **Decision 1:** customer advances (2110) and supplier prepayments (1110) are separate accounts.
- **Decision 5:** there is one VAT control account (2200).

- **Decision 2:** no VAT is posted on an advance. The payment screen tells the user to invoice a deposit first.
- **Decision 3:** a write-off posts the full amount to bad debts and leaves VAT alone. The VAT returns page shows when relief may be available and which bills are over six months unpaid. An accountant posts the adjustment.
- **Decision 4:** exempt sales can be recorded, but they stop the VAT return for that period.
- **Decision 6:** months covered by an approved VAT return can't be unlocked.

Decisions 2, 3, 4 and 6 need a UK VAT specialist. So do these questions from Phase 5:

1. **Box 6 and "No VAT" sales.** HMRC wants some sales outside UK VAT in box 6, such as services to customers abroad, but not money that isn't a sale. The app has one "No VAT" code for both, so it leaves them out, warns, and lets an accountant add them. Is that enough, or should there be two codes?
2. **Dropping the pence in boxes 6 and 7.** Is that right, rather than rounding to the nearest pound?
3. **Cancelled invoices as corrections.** Should every cancellation of VAT from an earlier return count towards HMRC's error limit?
4. **Late bills.** Is it right to give them a later tax point and not count them as errors?
5. **Pocket money.** Are charges such as hairdressing and chiropody really spent on the resident's behalf, so they have no VAT and aren't your income? If you add a margin, the margin is income.

## Quotes, repeating entries and bank rules (Phase 7)

- **A quote never posts anything** and is never on a VAT return. It is priced by the same code as an invoice. Making its invoice works out the VAT again on the invoice date, and the screen says so if the total changed.
- **A repeating entry only makes drafts.** A person checks and approves each one, under the same limits as any other. Its date is its due date, even if it is made late.
- Dates are counted from the first one, so 31 January is followed by 28 February and then 31 March.
- Starting again after a pause doesn't make the dates that were missed.
- A repeating bill has no supplier's number, because that is new each time.
- **A self-reversing journal** posts its reversal at the same time, dated later. One approval covers both. It can't be reversed a second time.
- **A bank rule** codes a line through the same function as a person, with the same VAT and approval limits. It leaves a line alone when it may be a duplicate, when an entry for the same amount is in the books within 10 days, when an unpaid invoice or bill has the same amount, when the amount needs approval, or when a person undid a rule on it before.
- A rule can't make transfers or use a control account, VAT or suspense.
- **For your accountants:** a rule that claims VAT assumes you hold a VAT invoice or receipt for every line it codes. Is that right for each supplier?

## Imports (Phase 10)

- A trial balance import only makes a draft. An account is matched by its code, then its full path, then its role (debtors, creditors, VAT control, retained earnings), then a name that only one account has. The app never guesses between two.
- Each unpaid invoice or bill follows the same rules as typing it in: dated on or before the opening balances, a number from the old system, no duplicates, no VAT. A minus amount is a credit note.
- **For your accountants:** check that "Profit and loss account" in your old trial balance really is retained earnings, because the import treats it as that.
