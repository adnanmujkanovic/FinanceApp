# FinanceApp

Personal iOS expense tracker for one household (BAM, BBI + Intesa + Cash). Log a spend in
under 5 seconds, let the category fill itself, and keep everything in a store Claude can query.
Product and technical spec: see the Expense tracker spec PDF (Dec 2, 2026).

## Status

| Build-plan step | State |
|---|---|
| Week 1: data model, quick-add sheet, Today and Entries, local store | Written, **not yet compiled** |
| Backend schema (Supabase, RLS, household bootstrap, CSV view) | Written, **not yet applied** |
| Week 2: widgets, lock-screen widget, Control, Siri intent | Not started |
| Week 3: Supabase sync, categorize Edge Function (Haiku) | Not started |
| Week 4: Month view, CSV mirror task, TestFlight | Not started |

The code was written on Linux without a Swift toolchain, so expect a few compile fixes on first
open in Xcode. The pure logic (money, keypad, categorizer, budget math, frequent items) has unit
tests in `FinanceAppTests/`.

## Open it in Xcode

Needs a Mac with Xcode 16+ (iOS 18 SDK).

```sh
brew install xcodegen
xcodegen generate        # creates FinanceApp.xcodeproj from project.yml
open FinanceApp.xcodeproj
```

Before running on a device:

1. Change the bundle id prefix in `project.yml` (`com.example`) to your own.
2. Change the App Group (`group.com.example.financeapp`) in `project.yml` **and**
   `AppGroup.identifier` in `FinanceApp/Data/ExpenseStore.swift` to match.
3. Pick your team under Signing & Capabilities.

## Layout

```
project.yml                     XcodeGen project (iOS 18, SwiftUI + SwiftData)
FinanceApp/
  Models/Models.swift           SwiftData models; amounts are integer fening, relations are UUIDs
  Logic/                        Money + keypad, text normalizer + categorizer, budget math, frequent items
  Data/                         ExpenseStore (all writes), Seeder (categories, accounts, keyword rules)
  Views/                        Root tabs, QuickAddSheet, Today, Entries, Edit, Settings
FinanceAppTests/                Unit tests for Logic/
supabase/migrations/0001_init.sql
```

## Categorization

1. Memory: normalized item text maps to the category last chosen. Every manual fix overwrites it.
2. Keyword rules: Bosnian starter list (Konzum, Hifa, apoteka, BH Telecom, ...).
3. Claude Haiku via a Supabase Edge Function for unseen items (week 3). Until then they stay
   "Uncategorized" and are one tap to fix.

## Backend

`supabase/migrations/0001_init.sql` creates the tables, RLS per household, a latest-`updated_at`-wins
trigger, `create_household` / `join_household` RPCs (the creator gets the category and account seed;
the partner joins with an invite code), and the `expenses_csv` view whose columns match the
existing file (`date,item,category,amount_bam,account,member,labels,id,updated_at`).
Nothing has been applied to a live project yet.

## Decisions so far

- Partner logs from day one, so households and members are in the schema and Settings has member management.
- Supabase project not created yet; the migration is for review first.
- Default member is "Me" until you rename it in Settings.
