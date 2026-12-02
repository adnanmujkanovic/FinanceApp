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

```sh
brew install xcodegen
xcodegen generate
open FinanceApp.xcodeproj
```

Before the first run, in `project.yml` and `Shared/Data/ExpenseStore.swift` replace `com.example` and
`group.com.example.financeapp` with your own ids (the App Group must match in both places), pick your
signing team, then run on a device. Widgets, the Control and Sign in with Apple need a real device.
For the family: Product → Archive → upload to TestFlight (Apple Developer account, 99 USD a year).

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
