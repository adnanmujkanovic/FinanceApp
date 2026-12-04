# Setup

Everything below is a one-time job. The app works without any of it (offline, local only); steps 1 to 4
turn on family sync, Claude categorization and chat access.

> **Status:** the project `finance-expense-tracker` (eu-central-1, ref `avyrslhwefiehmuykkjc`) is created, both
> migrations are applied and the `categorize` function is deployed. Still to do: the Anthropic key secret (step 3)
> and the Apple provider (step 2). `Config/Local.xcconfig` already points at the project.

## 1. Supabase project

1. Create a project in an **EU region** (Frankfurt or similar) at supabase.com.
2. Apply the migrations in order, from the SQL editor or `supabase db push`:
   - `supabase/migrations/0001_init.sql`
   - `supabase/migrations/0002_sync_and_planning.sql`
   - `supabase/migrations/0003_income.sql`
   - `supabase/migrations/0004_loans_cards_income_sources.sql`
   - `supabase/migrations/0005_bill_inbox.sql`
   - `supabase/migrations/0006_bank_statements.sql`
   - `supabase/migrations/0007_payment_orders.sql`
   - `supabase/migrations/0008_card_payments.sql`
   - `supabase/migrations/0009_catch_up.sql`
   - `supabase/migrations/0010_investments.sql`
   - `supabase/migrations/0011_order_threshold_and_retries.sql`
   - `supabase/migrations/0012_family_hub.sql`
   - `supabase/migrations/0013_advisor_snapshot.sql`
   - `supabase/migrations/0014_event_icon_kids.sql`
   - `supabase/migrations/0015_household_hub.sql`
   - `supabase/migrations/0016_chores_split_push.sql`
   - `supabase/migrations/0017_loan_paid_from_salary.sql`
   - `supabase/migrations/0018_position_value.sql`
   - `supabase/migrations/0019_income_one_off.sql`
   - `supabase/migrations/0020_properties.sql`
   - `supabase/migrations/0021_null_missing_account_refs.sql`
   - `supabase/migrations/0022_event_pickup.sql`, `0023_investments_member_write.sql`
   - `supabase/migrations/0024_planning_extras.sql`
   - `supabase/migrations/0025_pocket_money.sql`
   - `supabase/migrations/0026_income_savings_only.sql`
   - `supabase/migrations/0027_income_savings_goal.sql`
   - `supabase/migrations/0028_routines.sql`
   - `supabase/migrations/0029_event_series.sql`
   - `supabase/migrations/0030_family_records.sql`
3. Optional check: `supabase/tests/00_auth_stub.sql` and `01_behaviour.sql` exercise row-level
   security, the household invite flow, newest-wins conflicts and the CSV view. They are written for a
   scratch Postgres (they create fake `auth` objects), so **do not run them on the real project**.

## 2. Sign in with Apple

1. Apple Developer account → Identifiers → your app id → enable **Sign in with Apple** and **App Groups**.
2. Supabase → Authentication → Providers → **Apple**: enable it and set the *Client ID* to the app's
   bundle id (`com.example.financeapp` unless you changed it). Native sign-in with an id token needs no secret key.

## 3. Categorization (Claude Haiku)

```sh
supabase link --project-ref <ref>
supabase secrets set ANTHROPIC_API_KEY=<your key>
supabase functions deploy categorize
supabase functions deploy advise
```

The key lives only in Supabase secrets. The app calls the function with the signed-in user's token; the
function reads the household's categories and 30 latest labeled entries under that same token (so row-level
security applies) and returns `{category_id, confidence}`.

## 4. Point the app at the project

Edit `Config/Local.xcconfig`:

```
SUPABASE_HOST = abcdefghij.supabase.co
SUPABASE_ANON_KEY = <publishable key from Project Settings → API>
```

The publishable key is designed to ship inside apps; row-level security is what protects the data.
Never put the service-role key here.

> **Free Apple ID (simulator) builds:** the project does not request the Sign in with Apple capability, because
> personal teams cannot use it. The app builds and runs in the iOS simulator; sign-in with Apple (and so sync) stays off
> until the paid account is active and the two commented lines in `project.yml` are restored.

## 5. Build and install

1. Edit `Config/Local.xcconfig` (the only file you change):
   - `DEVELOPMENT_TEAM`: your Team ID from developer.apple.com/account → Membership details.
   - `BUNDLE_PREFIX`: your own reverse-domain prefix, for example `com.yourname` (not `com.example`). The app, widgets,
     tests and App Group ids are all built from it, so nothing else needs editing.
2. `xcodegen generate`, then open `FinanceApp.xcodeproj`.
3. Xcode → Settings → Accounts: sign in with the Apple ID of the developer account.
4. In each of the three targets, Signing & Capabilities should now show your team with no red errors. Xcode registers the
   app ids, the App Group and Sign in with Apple for you.
5. Supabase → Authentication → Providers → Apple: enable it and put the **app's bundle id** (`<prefix>.financeapp`) in
   the client IDs.
6. Plug in the iPhone, enable Developer Mode on it (Settings → Privacy & Security), choose it as the run destination, press ⌘R.
   First time only: on the phone, Settings → General → VPN & Device Management → trust your developer certificate.
7. For the family: Product → Archive → Distribute → App Store Connect, then add your wife as an internal tester in TestFlight.

For a free Apple ID (simulator only) delete the two `applesignin` lines in `project.yml`; personal teams cannot sign them.

## 6. First run

1. Open the app, enter your name.
2. Settings → Family sync → sign in with Apple → **Create household and upload my data**.
3. Your partner installs the app, signs in with their own Apple ID, and enters the invite code shown in
   Settings → Family sync. Their starter categories are replaced by the household's.
4. Settings → Accounts: set today's real balances and the BBI overdraft limit.
5. Budget tab: set category budgets. "Left today" appears once there is a budget.
6. Action button: iOS Settings → Action Button → Controls → *Log expense*.
7. Add the widget: long-press the home screen → + → Finance. Lock-screen widgets are added from the lock screen editor.

## 7. Claude project: chat access and the CSV mirror

- **Live questions.** With the Supabase connector enabled in this project, ask things like "how much did we
  spend on food this month vs November?". Claude queries the `expenses` table (or the `expenses_csv` view) directly.
- **Daily CSV mirror.** A scheduled task in this project at 23:00 local time should run
  `python3 scripts/mirror_csv.py` with `SUPABASE_URL` and `SUPABASE_SERVICE_KEY` in the task's secrets, and
  commit `expenses/expenses.csv`. If the task can only use the connector, have it run
  `select * from expenses_csv` and write the rows with the same columns. Create the task once the project
  exists; there is nothing to mirror before then.
- **Logging by chat.** A spend logged in chat should be an `insert into expenses (...)` (set `household_id`,
  amount in fening, `updated_at = now()`), not a CSV edit; it appears in the app on the next sync.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| "Supabase is not configured" in Family sync | `Config/Local.xcconfig` is empty, or you did not re-run `xcodegen generate` |
| Sign-in fails with "invalid id token" or "nonce" | Apple provider's Client ID is not the app's bundle id |
| "invalid invite code" | Code rotated (Settings → Family sync → New code), or typed with a space |
| Entries stay "Uncategorized" | Function not deployed, `ANTHROPIC_API_KEY` missing, or phone offline: they are retried on the next sync |
| Widget shows stale numbers | Open the app once; widgets reload after every save and every 30 minutes |
| Widgets show empty data | App Group id differs between `project.yml` and `AppGroup.identifier` |

## Alerts when someone assigns you something (push)

The database calls the `notify` Edge Function when a task is assigned, an item is added to the shopping list or a
calendar event is created. It needs an Apple push key:

1. developer.apple.com → Certificates, Identifiers & Profiles → Keys → create a key with **Apple Push Notifications service (APNs)**. Download the `.p8` file once.
2. Supabase → Edge Functions → Secrets: `APNS_KEY_P8` (the whole file contents), `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_BUNDLE_ID` (the app's bundle id).
3. Both phones open the app once and allow notifications. Until the secrets exist the function answers "apns is not configured" and nothing is sent.

Xcode builds use the sandbox push server, TestFlight builds the production one (picked automatically).

## Siri

"Add a task in Family" / "Add a chore in Family" (Siri asks who and what), "What chores do I have left in Family",
"What is on the calendar in Family", "What is on the shopping list in Family".

## Backup

Settings → Data → Back up everything creates a JSON file you can save to Files or iCloud Drive.
