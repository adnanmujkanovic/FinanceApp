# Review: tests, competitors, gaps

Written 2 Dec 2026, after building weeks 1 to 4 and v1.1. Competitor facts come only from the spec's research
table (Coins, Spendee, Wallet by BudgetBakers, YNAB, Copilot Money, Monarch, Expensify); they were not re-checked
against live App Store pages.

## What was verified, and what was not

| Area | How | Result |
|---|---|---|
| Postgres schema, RLS, RPCs, trigger, CSV view | Ran both migrations on a real Postgres 16 with a stubbed Supabase `auth` schema; `supabase/tests/01_behaviour.sql` | Pass: outsiders see nothing and cannot write in; invite join works and bad codes are rejected; a second household is refused; an older upsert is ignored and a newer one applied; `expenses_csv` reproduces the spec's example row character for character |
| Edge Function `categorize` | Run in Node with mocked Supabase and Anthropic | Pass: forced tool call, category enum limited to the household's active categories, archived-category examples dropped, bad answers become null, confidence clamped to 0..1, 401/400/405/502 paths |
| CSV mirror script | Format check against the spec row | Pass |
| Swift unit tests (`FinanceAppTests/`) | **Not run**: no Swift toolchain in this environment | Written, never executed |
| Swift compile, SwiftUI layout, widgets, Control, Siri, Sign in with Apple | **Not run, not seen** | Unverified; only a bracket-balance lint and a manual read-through were possible |

Treat the Swift side as "carefully written, needs a first build". The most likely first-build issues are
SwiftData macro quirks (`@Model` convenience initializers, `#Predicate` on optionals), WidgetKit/AppIntents
signature details, and XcodeGen plist keys.

## Pass 1: against competitors

Only claims the spec's research supports are listed as "known for"; everything else about those apps is unchecked.

| Capability | Known for it (per the spec) | This app |
|---|---|---|
| Two-tap / widget entry, repeat suggestions | Coins (pull-down add, Smart Suggestions), Spendee (widget) | **Yes**: one-tap repeat items on the widget, keypad-first sheet |
| Shortcuts / Siri / Action button | Coins | **Yes**: Control (Action button, Control Center, lock screen), Shortcuts action |
| Learns from one correction | Copilot Money | **Yes**: memory tier overwrites on every fix |
| Left per day, category budgets | Spendee, Wallet | **Yes** |
| Multiple accounts, templates, planned payments | Wallet | **Yes**: accounts with balances, planned payments with reminders |
| Savings goals / pots, budget assigned at payday | YNAB | **Yes** (pots, funding); payday assignment is manual |
| Recurring bill tracking | Copilot Money | **Yes** (planned payments, "due soon", paid state) |
| Shared household, couples view | Spendee, YNAB, Monarch | **Yes**: invite code, member on every entry |
| Categories that can be merged | Coins reviewers complain it cannot | **Yes**: merge moves every entry, learned item and budget |
| No paid tier | Most apps gate budgeting or sync | **Yes** (Supabase free tier, a few cents of Haiku) |
| Ask your data questions in chat | none listed | **Yes**: the Claude project |
| Receipt / screenshot reading | Coins, Expensify | **No** (spec: Later) |
| Apple Watch | Coins | **No** (spec: Later) |
| Bank sync | US apps | **No**: unavailable for BBI and Intesa, manual entry is the design |

Gaps found in pass 1 and what was done:

| Gap | Action |
|---|---|
| Category was invisible after save | Toast with the category as an editable chip (spec) |
| Widget save had no way back | 3-second "Saved, tap to undo" state |
| Low-confidence Claude guesses had no resolution | "Check" badge is a button: tap to accept (teaches memory) |
| No way to see what an account holds | Account cards with balance and overdraft usage |
| Finance data visible to anyone holding the phone | Optional Face ID lock |
| Budgets only on paper | Budget tab, pots with funding, planned payments, nudges at 80% and 100% |
| iPad / wide screens | Sidebar layout at regular width, readable-width columns, all orientations on iPad |
| Partner phone would duplicate seeded categories | Join replaces the local seed and remaps existing entries by name |

## Pass 2: after the fixes

Things still missing that a user of those apps would notice, and the call made:

| Gap | Call |
|---|---|
| Deleted something by accident | **Added** Recently deleted (restore) |
| Find an entry by amount | **Added** (search matches the amount prefix) |
| "Am I spending more than last month?" | **Added** percent change vs previous month on the Month screen |
| Refresh by pulling down | **Added** pull-to-sync on Today and Entries |
| Income and salary | **Added later** (migration 0003): income entries, account balances include them, income vs spent on Month. Month close and carry-over are still not built |
| Who spent what | **Added later**: member chip on entries, member filter, "Who spent what" card on Month |
| Bank SMS to expense | **Added later**: Shortcuts action with a permissive parser (see docs/AUTOMATIONS.md); tuned on invented samples, not real messages |
| Bills from email | **Added later**: bills inbox filled by a Claude scan of Gmail |
| Receipt photo / screenshot to expense | Not added: Later in the spec; needs a vision call in a second Edge Function |
| Revolut account and stocks | **Added later** from the exported CSV (no API exists for personal accounts). Spending and holdings yes; live prices no, so holdings show cost and the total is the statement value |
| Catch up on past months at first sign-in | **Added later**: the app files a request and shows its status; Claude (with Gmail access) runs docs/CATCHUP.md. Text messages cannot be collected on iPhone. It is started by asking Claude, not fully automatic yet |
| Card receipts from Monri / CorvusPay | **Added later**: BAM receipts become expenses, linked to anything already logged; foreign-currency receipts are left to the statement import |
| Payment-order approval emails | **Added later**: recorded as expenses at once, closes a bill with the same amount, links to the statement line later (see docs/AUTOMATIONS.md) |
| Bank statement import (PDF) | **Added later**: parsers for BBI and Intesa current-account statements, matched against manual entries, with a balance check (see docs/AUTOMATIONS.md). Credit card statements and other banks need their own parser |
| Apple Watch | Not added: Later |
| Multi-currency | Out of scope in the spec |
| Automatic recurring entries (log the bill without tapping) | Not added on purpose: "Mark paid" keeps amounts honest, since bills vary |
| Per-category default account | Column exists (`default_account_id`) but no UI; low value with three accounts |
| Background sync while the app is closed | Not added: sync runs on launch, on foreground, on connectivity and within 1.5 s of a save. Widget and Siri saves wait for the next app open to upload |
| Conflict UI | Not needed: latest `updated_at` wins per row, both client and server |

## Known limitations

- **Recurring payments are monthly only.** Planned payments (kindergarten, rent, phone, utilities) and expected income repeat once a month on a chosen day. Yearly bills (insurance, registration) or "every 3 months" are not modelled yet.
- **No transfers between accounts.** Paying a card from a current account is not a special action. Type the new "Balance today" on both accounts, or the card payment shows as spending if you log it as an expense.
- **Loan balances are your numbers.** The app lowers the balance by the payment minus a simple monthly interest estimate; banks round and charge fees differently, so correct the balance from the bank statement now and then.

- **Widget and Siri saves upload later.** They write to the shared local store; the app uploads on its next open.
  Claude categorization of an item the phone has never seen also waits for that sync.
- **Siri phrases cannot hold free numbers.** "Log expense in Finance" then answer two questions, or pass values in
  Shortcuts.
- **Bills on the 29th to 31st** are due on the last day of shorter months; reminders cap at the 28th.
- **Pot balances are manual.** Funding adds to the balance and logs a Savings transfer; spending from a pot is not modelled.
- **Account balances** are opening balance minus logged spend. There is no income tracking yet, so for a salary
  account set the opening balance to what you want the app to start from.
- **iPhone "Duo".** There is no such iPhone. The layout targets every iPhone width (SE to Pro Max), iPad, and
  split-width multitasking; none of it has been looked at on a screen yet. Please check SE and a large Dynamic Type
  size first.
