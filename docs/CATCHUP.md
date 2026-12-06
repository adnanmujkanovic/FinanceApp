# Catch-up runbook (past 3 months)

What happens when the family taps **Collect the past 3 months** in the app (Settings → Catch up, offered after first
sign-in). The phone cannot read email or text messages, so the request is filed in Supabase and the **Claude project**,
which has the Gmail connector, does the collecting. Say to Claude: **"run the catch-up"**.

Needs: the household exists, the Supabase and Gmail connectors are on, and this repository's scripts are available.

## Steps

1. **Find the request**
   ```sql
   select id, household_id, months from backfill_requests where status = 'requested' order by requested_at limit 1;
   update backfill_requests set status = 'running' where id = '<id>';
   ```
2. **Real-time records first** (so the statements can link to them instead of duplicating):
   - Payment-order notices (`mBBI@bbi.ba`, `elba@intesasanpaolobanka.ba`): `import_notice.py`.
   - Card receipts (`ipg@monri.com`, `no-reply@corvuspay.com`): `import_receipt.py`.
   - Run the SQL each prints. Foreign-currency receipts are skipped on purpose.
3. **Monthly statements**, oldest to newest, for each bank (`izvodi@intesasanpaolobanka.ba`, `eizvodi@bbi.ba`):
   download the PDF, `import_statement.py <pdf> --check`, and only if it says "balances add up", run the SQL.
   Then re-run the **newest** statement of each bank with `--fix-balance` once, so the app's balance matches the bank.
   Statements of another kind (credit card, other account) are listed in the report, not imported.
4. **Bills** still owed (Telemach, m:tel, BH Telecom, the loan notice, invoices): add to `bill_inbox` with
   `source = 'gmail'` and `source_ref = <message id>`, skipping ones already paid by a matching payment order or statement line.
5. **Recurring patterns**: `select * from suggest_recurring('<household>', 4, 3);` lists rent, bills and salary-like
   income that repeat. Show them to the user and create Planned payments / Expected income **only after they confirm**.
6. **Cards**: `select distinct last4 from card_payments where household_id = '<id>' and last4 not in (select last4 from account_cards where household_id = '<id>');`
   Ask which account each unmapped card belongs to, then `select public.map_card('<household>', '<last4>', '<account name>');`.
7. **Close the request**
   ```sql
   update backfill_requests set status = 'done', finished_at = now(),
     summary = '{"statements": 6, "receipts": 22, "orders": 9, "bills": 4, "imported": 310, "held_for_review": 5, "note": "..."}'::jsonb
   where id = '<id>';
   ```
   Use `status = 'failed'` and a `note` if something stopped it. The app shows this summary in Settings → Catch up.

## What to tell the user afterwards
Counts of what was matched, added and held; every held line (transfers and amounts of 2,000 KM or more) so they can
choose import or ignore (`resolve_bank_line`); overdue or unpaid bills; any balance difference per account; the recurring
suggestions; and which cards still need mapping. Never print full account numbers.

## What is not collected, and why
- **Text messages:** iOS gives apps no access to past texts. New ones can be logged from now on with the Shortcuts action
  (docs/AUTOMATIONS.md). The statements already contain every transaction.
- **Foreign-currency receipts** (Apple, PayPal, Amazon, Netflix): the email has no BAM amount. The statement does.

## Privacy
Email content is read only to extract amounts, dates and merchant names. Bills, statements and transactions stay in the
Supabase project; the repository holds code and invented test data only.
