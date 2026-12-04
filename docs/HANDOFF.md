# Handoff notes (read this first in a new session)

Last updated 2026-12-04. Branch: `claude/gifted-clarke-jtortk`. Supabase project `avyrslhwefiehmuykkjc`.

## State of the work
- All Swift written since the "family hub" pivot is **uncompiled** (no Swift toolchain in the cloud container). First job on the laptop: `git pull`, `xcodegen generate`, build in Xcode, fix errors, run the tests.
- Migrations 0020-0026 are applied live and in `supabase/migrations`.
- Edge functions deployed: advise, categorize (tool_choice auto, v12), notify, interpret.

## Built recently (needs testing in the app)
- Records hub (birthdays/gifts, health, car, school, trips with packing lists; one `family_records` table, reminders 14d/1d before), "This evening" card on Today, receipt scanning (edge function `receipt`, photo picker in quick add), foreign currency in quick add (EUR fixed, SEK/USD/GBP editable rate), real spend per property (by label or name), "Hide money on this phone" switch in Settings (soft hide, nothing deleted). Migration 0030 applied.
- Weekly repeating events (`EventSeries`: next 8 weeks created as normal events with deterministic ids), meal plan "add the week's ingredients to the shopping list", Subscriptions (detects monthly payments, adds them as planned payments), Monthly review (Budget) plus a reminder on the 1st. Migration 0029 applied.
- Routines (checklists on Today for chosen weekdays; ticks stay on each phone), extra-job what-if screen (Budget), backup now includes income sources/bills/routines plus a monthly 1st-of-month reminder, "Say it" Lock Screen/Action button control. Migration 0028 applied.
- Payday card on Today (one tap "Received", optional auto-record).
- Cash wallet: ATM withdrawals are transfers (label `transfer`), not spending; `CashTransfer.sync` runs when the app opens and credits the "Cash wallet" account (income id == expense id).
- Yearly/quarterly planned payments (`everyMonths`, `anchorMonth`), reminders per month.
- Properties: rent, yearly costs, gross/net yield. Expected money (profit share) with suggested split. Net-worth history chart. Card APR and monthly interest. Budget "fixed costs" card, "free to spend" line on Today, 12-month forecast.
- Pocket money: ledger (`pocket_entries`), chores with rewards, hub tiles.
- Savings-only income switch (rent can be kept out of "free to spend"), now with an optional goal it feeds when received (`IncomeReceiver`), and a Savings screen (Budget → Savings) with per-month total, saved this year, and months to each goal. Migrations 0026 and 0027 applied.
- Say it (voice entry), widget items, pickup person, home balance, properties.

## Redesign "F, day timeline" (built 2026-12-04, uncompiled)
- `Palette` (sand, cream card, forest green, terracotta for what needs you), `RingGauge`, `TimelineRow`, `sandBackground()` in `Theme.swift`; accent colour is now forest green.
- Today: ring + "left to spend" hero, then a "Your day" timeline (events in time order, bills due with a "Paid" button), then tasks, shopping, evening, routines, payday, spent today.
- Tabs: Today, Family, centre "+" (tap add, long press say it), Money (Spending/Expenses/Budget segmented), Me (settings). Wide screens keep the sidebar and the floating button.
- Also built: Family grouped Plan/Kids/Home, Pocket money kid chips + yellow balance card, Add sheet (Say it/Receipt cards, capsule Save), Money Overview tab, wide layout shows Today beside Family.
- Phone layout now uses the system TabView (real glass on iOS 26, tab bar minimises on scroll) plus a glass bottom accessory (Add + mic); floating add button remains for iPad and iOS < 26. `AppBackground` gives glass soft colour to refract.
- Liquid Glass (iOS 26+, falls back to frosted material before): `glassSurface` in Theme.swift on the floating tab bar, add button, Paid pill, Say it card. Needs Xcode 26 to compile the glass path (guarded by `#if compiler(>=6.2)`).
- Mockups: https://claude.ai/artifact/JsLXPcKifFS2fYSCNR3VGZ (options D/E/F, dual-screen boards). To polish after building: child screens inside Money keep their own nav bars; other list screens still use system colours.

## Manual data fixes done on the server (the app has not made these)
- 2026-12-03 "Kes" 50 KM on Intesa marked transfer + 50 KM income into Cash wallet.
- 2026-12-04 expense "Pocket money (daughter)" 30 KM from Cash wallet (category Kids and school). Not yet in the pocket-money ledger because no child goal exists and it is not known which daughter.
- 36 uncategorized expenses categorized by merchant keyword; about 90 remain (bank codes, standing orders, references).

## Open items
- Create a savings goal per daughter with her name as owner (Budget → Savings goals) so Pocket money works; then add the 30 KM to the right child.
- Decide which income sources are "savings only" (the two rents?) and switch it on.
- "Doner" 20 KM on 2026-12-04 has no account (cash or card?).
- Card 1105 (Uniqa 80.50 KM) account unknown; card APR values not entered.
- APNs push needs secrets in Supabase: APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID=UWLH283JYH, APNS_BUNDLE_ID=com.adnan0505.financeapp.
- Add wife to the household / TestFlight, then disable sign-ups.
- ASA loan balance (12,690.50) check; Intesa/BBI statements after October; 17 held bank lines.
- "Edit properties" freeze: never reproduced; if it happens, ask whether crash or hang and for the Xcode message.

## Ideas not built yet
"can I spend this?" quick check, reading merchant and amount from bank-card emails.

## Conventions
- User preference: do not ask for permission, just do it. Commit with the Co-Authored-By and Claude-Session trailers, push to the branch above, no PRs unless asked.
- Sync pattern for a new SwiftData model: model + DTO + pushTable/pullTable (SyncEngine) + Backup + Household reset + Persistence schema (ExpenseStore) + `SyncFlagged`/`Identifiable`; synthesized Codable drops nil optionals, so encode nullable fields explicitly.
- Money is fening integers; BAM/EUR 1.95583; household id `e74da5a4-10ab-4884-bf15-a0fc0a7741c8`.
