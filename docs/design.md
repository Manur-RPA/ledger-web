# Design

A banking app is the model: calm white cards on pale green, and one dark card that holds the money in the bank.

## Green and white, each with one job

| Colour | Job | Where |
| --- | --- | --- |
| White, on pale green `#f1f7f3` | Calm. The work sits on it | Every card, table and form |
| Forest `#0b3a2a` | The anchor. One dark panel on a screen | The balance card, website panels, footer |
| Emerald `#0b7a50` | Anything you press | Buttons, links, the page you are on, income in charts |
| Leaf `#7fe3b2` | Light on forest, never on white | Buttons and lines on a forest panel |

Red means wrong or overdue. It never decorates, and words always say the same thing. Light and dark modes both pass the WCAG AA contrast ratio for text: the lowest pair is 4.63 to 1, where 4.5 is needed.

In charts, income is `--one` and costs is `--two`. Both have a name beside them and a table of the same figures, because two greens alone are not enough for everyone.

**The double line** is what an accountant draws under a finished total. It is the app's signature: under totals, and drawn when a journal balances.

Headings use Figtree. Everything else uses IBM Plex Sans, with figures that line up. Icons are Lucide, always beside a word.

## Shape

Cards have a 20 px corner, fields 10 px, and buttons are fully round. A form placed straight on a page gets its white card from `globals.css`. Inside another box, add the `card` class.

## Movement

Strong, with three rules: it never delays a click, it never hides a figure for more than a moment, and people whose device asks for less movement get none.

| Size | What moves | Time |
| --- | --- | --- |
| Large | A page arrives one part after another. Website sections rise as you scroll | 460 ms |
| Middle | Charts draw themselves, big figures roll into place, bars and rings fill, cards lift, boxes open | 260 to 1,100 ms |
| Small | A button gives way and light crosses it, an icon leans in, a changed number flashes, a wrong field shakes | 140 to 700 ms |

Every figure is in the page from the start, so a screen reader or a quick reader never waits for the movement. Nothing moves in print.

## Psychology we use, and what we don't

- **One dark card.** The eye goes to the balance first, because nothing else is dark.
- **Progress.** Getting set up shows what is already done, so it is easier to finish.
- **Less to remember.** Home says what is waiting. The New button and Ctrl+K reach everything.
- **Relief.** Being up to date, or balanced, looks finished.

We never use false urgency, invented reviews or numbers, hidden costs, ticked boxes, or guilt. This is people's money, and UK consumer and advertising rules forbid most of these.

## Not like QuickBooks

The app follows habits that all bookkeeping software shares, such as a menu on the left and invoices under Sales. The layout, words, icons and Find box are our own. Don't copy screens, wording, icons or colours from another product.

QuickBooks' own brand is also green. Ours is a deep emerald and forest, not its bright green. Keep it that way, and keep the name and logo clearly different.

The style was inspired by component galleries such as 21st.dev. No code from there is used. If you ever add some, check its licence first.
