# FinanceApp

Personal iOS expense tracker for one household (BAM; BBI overdraft, Intesa, Cash). Log a spend in under
5 seconds from the home screen, lock screen, Action button or Siri; Claude picks the category; the data lives in a
Supabase database that both phones and the Claude project can read. Spec: *Expense tracker iOS app: product and
technical spec* (Dec 2, 2026).

## Status

| Area | State |
|---|---|
| Backend: schema, RLS, household RPCs, conflict trigger, CSV view | Written and **tested on Postgres 16** (`supabase/tests/`). Not applied to a live project. |
| Edge Function `categorize` (Claude Haiku) | Written and **tested with mocks** in Node. Not deployed. |
| CSV mirror script | Written and format-tested. Scheduled task not created (needs the live project). |
| iOS app (weeks 1 to 4 and v1.1 scope) | Written. **Never compiled or run**: no Swift toolchain was available. Expect a few first-build fixes. |

Details, competitor comparison and known gaps: [docs/REVIEW.md](docs/REVIEW.md). Setup: [docs/SETUP.md](docs/SETUP.md).

## What it does

- **Capture:** keypad-first quick-add sheet, frequent-item chips, "Saved" toast with an editable category chip, offline queue.
- **Entry points:** home widget (small/medium) with one-tap repeats and 3-second undo; lock-screen circle and
  "left today" rectangle; Control for Control Center, lock screen and Action button; Siri/Shortcuts "Log expense".
- **Categorize:** memory of past corrections, then Bosnian keyword rules (editable), then Claude Haiku through an Edge
  Function (the app never holds the API key). Low confidence shows "Check"; tap to accept.
- **Month:** spent vs budget per category and group (Needs / Wants / Savings), left per day, daily chart, change vs last
  month, account balances with BBI overdraft usage.
- **Family hub:** a Family tab with savings **goals** (each opens a tile that fills with colour as you save, with deadline and monthly amount needed; credit cards and loans use the same bars), a shared **calendar** (trips, kids' activities with an icon that says what it is, which daughter it is for, who takes them and who is going; a reminder one hour before; a Navigate button that opens Apple or Google Maps; and it can show chosen phone calendars, such as the family Google calendar, read-only) and the **AI advisor** (Claude reviews accounts, cards, loans, spending and goals and suggests a repayment order and a monthly split; suggestions, not financial advice). The advisor runs in the `advise` Edge Function (migration 0012 and 0013, same `ANTHROPIC_API_KEY` as `categorize`).
- **Household:** a shared **shopping list** (add with Siri, tick items in the shop, log the receipt total as a grocery expense with one tap), **tasks and chores** (owner, due date, 09:00 reminder, repeat every N days/weeks/months/years, so tire swap and insurance renew themselves), a **week view** plus a Sunday 19:00 notification summarising the coming week, a **meal plan** that can send ingredients to the shopping list, **documents** with photos in a private Supabase Storage bucket and expiry reminders 60 and 14 days ahead, and **pocket money** goals (name a child on a goal).
- **Siri questions:** "What is on my to-do", "What is on the calendar (today, tomorrow, this week)", "What is on the shopping list", "What is for dinner", "Add to the shopping list", each followed by "in Family". Answers contain no money.
- **Home tablet:** Settings → Home tablet → "Use this device as the home display". The tablet shows today's calendar, tasks, shopping and meals, and nothing about money. It stops syncing money tables and deletes the local copy; leaving the mode needs the device passcode.
- **Budget:** category budgets, savings pots with funding, planned payments (rent, utilities, phone) with reminders and "Mark paid".
- **Entries:** search by item, category, label or amount; filters; bulk re-categorize; swipe edit/delete; recently deleted; CSV export.
- **Household:** Sign in with Apple, invite code for the partner, last-write-wins sync per row. Each entry shows who logged it, Entries can filter by person, and Month has a "Who spent what" split.
- **Income:** log salary or other money in (Budget tab), or set up recurring expected income (salary, rent from each tenant) and tap "Mark received". It adds to the account balance; Month shows income vs spent and where income comes from.
- **Cards and loans:** credit card and overdraft accounts with limits and negative balances ("Balance today" lets you type what the bank shows). Loans track what is left, interest, monthly payment and payoff date; "Record payment" logs the spend and lowers the balance by the principal. Month has a "What you owe" card.
- **Collecting bills:** a bills inbox on Today and Budget (Claude fills it from Gmail), and a Shortcuts action that turns a bank SMS into an expense. Card receipts from Monri and CorvusPay and payment-order approval emails from BBI and Intesa are recorded as expenses within minutes. Monthly BBI and Intesa PDF statements are imported automatically: matched against your entries, missing lines added, transfers held for review, balance checked. See [docs/AUTOMATIONS.md](docs/AUTOMATIONS.md).
- **Say it:** the microphone button (and Siri, "Tell Family something") turns one sentence into an expense on the right card, a task or chore for someone, or shopping items; it shows what it understood before saving.
- **Planning:** yearly and quarterly bills with reminders, a payday card on Today (one tap records salary or rent), a cash wallet (ATM withdrawals are transfers, not spending), rent and yield per property, expected money such as the company profit share with a suggested split, a net-worth trend, card interest per month, and a budget page showing what is left after fixed costs.
- **Pocket money:** each child's goal doubles as their pocket money. Chores with a reward pay into it when ticked, and a ledger shows what came in and went out (monthly money, spending, cash paid out).
- **Catch-up:** after sign-in the app offers to collect the past 3 months from email (statements, card receipts, bills, payment notices); Claude does it from the project that has Gmail access. See [docs/CATCHUP.md](docs/CATCHUP.md).
- **Revolut:** the account and the investments are read from the exported consolidated statement (CSV): spending in BAM at the fixed euro rate, internal moves ignored, holdings and portfolio value under Budget → Investments. No live connection and no live prices.
- **Also:** budget nudges at 80% and 100%, optional Face ID lock, iPad sidebar layout, dark mode.

## Layout

```
project.yml                  XcodeGen project (iOS 18, SwiftUI + SwiftData)
Config/Local.xcconfig        Supabase host and publishable key
Shared/                      Compiled into the app and the widget extension
  Models/  Logic/  Data/  Intents/
FinanceApp/                  App target
  Views/  Sync/  Services/  Data/Seeder.swift  AppShortcuts.swift
FinanceWidgets/              Widget extension: home, lock screen, Control
FinanceAppTests/             Unit tests (written, not yet run)
supabase/migrations/         0001 schema, 0002 sync + planning, 0003 income, 0004 loans + cards + income sources, 0005 bill inbox, 0006 bank statement import, 0007 payment orders, 0008 card payments, 0009 catch-up, 0010 investments, 0011 order threshold + decline retries, 0012 family hub (goals look, calendar, advice), 0013 advisor snapshot, 0014 event icon + kids, 0015 shopping, tasks, meals, documents (+ storage bucket), 0016 chore rotation + rewards, shared costs, push tokens and triggers
supabase/functions/categorize/
supabase/tests/              Postgres behaviour tests
scripts/mirror_csv.py        Database -> expenses/expenses.csv
expenses/expenses.csv        The mirror file (header only until the first run)
docs/                        SETUP.md, REVIEW.md
```

## Quick start (on a Mac)

```sh
brew install xcodegen && xcodegen generate && open FinanceApp.xcodeproj
```

Replace the `com.example` ids and App Group first (see docs/SETUP.md). The app runs fully offline with no Supabase configured.
