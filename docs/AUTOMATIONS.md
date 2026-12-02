# Automations: bank SMS and email bills

## Bank SMS to expense (iPhone Shortcuts)

The app has a Shortcuts action, **Log expense from bank SMS**. It reads the amount and merchant from the message
text and saves an expense (or income, for a deposit) without opening the app. It skips a payment if one with the same
amount was saved in the last 20 minutes, so a spend you already typed is not counted twice.

Set it up once per bank:

1. Shortcuts app → **Automation** → **New Automation** → **Message**.
2. **Message Contains** or **Sender**: the number or name your bank texts from (BBI, Intesa, ...).
3. Choose **Run Immediately** if iOS offers it for this trigger; otherwise you get a notification to tap each time.
4. Action: **Log expense from bank SMS**. Set *Message text* to the **Shortcut Input** (the message) and *Account name*
   to `BBI` or `Intesa`, matching the account names in Settings → Accounts.

Notes:
- It works offline. The entry syncs and is categorized the next time the app is open.
- The parser handles `15,50 KM`, `15.50 KM`, `1.234,56 KM`, skips figures after words like *raspolozivo* and *stanje*
  (balances), and treats an unclear message as an expense. The merchant is read after markers such as *kod*, *Opis*, *Trgovac*.
- It was written without real BBI or Intesa messages. Send me a few real ones (hide card numbers) and I will tune
  the parser and add them to the tests.

## Bills from email (Claude scans Gmail)

Claude, with the Gmail connector, finds bills and puts them in the **bills inbox**; the app shows them under
**Bills to pay** on Today and in the Budget tab.

How a scan works:
1. Search the last 60 to 90 days for bill senders and words (račun, faktura, uplatnica, dospijeće, invoice).
2. Open each match; take the vendor, amount and due date from the email body or its PDF.
3. Insert into `bill_inbox` with `source = 'gmail'` and `source_ref = <gmail message id>`. The unique index on
   `(household_id, source_ref)` makes re-scanning safe (use `on conflict do nothing`).
4. Skip marketing, order confirmations and bank statements (see below).

```sql
insert into bill_inbox (household_id, vendor, amount_fening, due_at, source, source_ref)
values ('<household id>', 'BH Telecom', 19830, '2026-11-25T00:00:00+01:00', 'gmail', '<message id>')
on conflict (household_id, source_ref) where source_ref <> '' do nothing;
```

Privacy: bill details and account numbers never go in this repository. They live only in your Supabase project,
which is protected by row-level security.

## Monthly bank statements

BBI and Intesa email a statement PDF every month. These are for **reconciliation**, not the inbox: compare the
closing balance with the app's account balance, and list statement lines that have no matching entry. Importing them
automatically is the "bank statement import" item the spec marks as Later; it needs a PDF parser per bank and matching
against manual entries.
