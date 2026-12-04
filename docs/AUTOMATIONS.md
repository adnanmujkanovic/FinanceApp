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

## Revolut (account and investments)

Revolut has no connection a personal app can use (its open-banking API is for regulated providers with a partner
agreement and an eIDAS/OBIE certificate), so it is read from the statement you export: **Revolut app → Accounts →
Statement → Consolidated, Excel/CSV**. One file covers every current account and the investments.

```sh
python3 scripts/statements/import_statement.py revolut.csv --check                                  # verify only
python3 scripts/statements/import_statement.py revolut.csv --household <uuid> > account.sql          # spending
python3 scripts/statements/import_statement.py revolut.csv --household <uuid> --investments > inv.sql  # portfolio
```
First add an account whose name contains "Revolut" (Settings → Accounts, type Current account). Run the first import with
`--fix-balance` once so the balance matches.

**Currency.** All spending is kept in BAM. Every line carries a euro value, even on the dollar account, and the BAM is
fixed to the euro at 1.95583, so the conversion is exact. No exchange rate is guessed.

**What each line becomes**

| Revolut line | Result |
|---|---|
| Merchant payment (shop, card) | Expense. Matched to anything you already logged with the same converted amount within 3 days |
| Fees (card delivery, plan fee) | Expense in "Fees and interest" |
| Refund | Income |
| Top-ups from your cards, exchanges, "To investment account", "To Robo portfolio" | Recorded as **internal** and ignored: money moving between your own accounts is not spending |
| "Transfer to/from" a person | Held for review (family or a payment: you decide) |
| Anything of 2,000 KM or more | Held for review |
| Kids & Teen account | Left out |

A top-up shows up on your BBI or Intesa statement as a purchase from "REVOLUT"; those lines are now held for review too,
so topping up Revolut is not counted as spending twice.

**Checks.** Each account's own running balance must add up to its closing balance, line by line. The dollar account is
checked in dollars (its euro balance drifts with the exchange rate, so a euro check would wrongly fail). If anything
disagrees, nothing is imported.

**Investments.** Holdings are bought units minus sold units, merged when the same fund appears under two codes, with what
they cost. The portfolio value is the figure printed on the statement; **there is no live price feed**, so the app shows
cost per holding and the statement value for the total (Budget → Investments). Importing a newer statement replaces
the old picture. Holdings are derived from the statement period, so use a statement that starts when the account was
opened, or at least before you bought what you still hold.

## One purchase, one entry

The same spend can reach the app four ways: you type it, the bank texts you, the shop emails a card receipt, and the
monthly statement lists it. They are recognised as one purchase and never added twice.

| First | Then | Result |
|---|---|---|
| You type it | The bank text arrives | The text **confirms** your entry (and fills in the account if you left it out) |
| The bank text arrives | You type it | Your entry **joins** the text's entry; a typed name replaces "Card payment" and the category is looked up |
| A card receipt email | You type it, or the text arrives | Both attach to the receipt's entry |
| Any of these | The statement | The statement line links to the existing entry (same amount within 3 days) |

How it decides: same amount, within 3 hours of each other (receipts: 12 hours, statements: 3 days), and the same account
when both are known. Each bank text confirms one entry and each typed entry joins one bank entry, so **two real coffees of
the same price stay two entries**. When your entry joined an existing one, the toast says so ("Matched with your bank text or
receipt, not added twice"). The widget buttons, Siri, the keypad, "Mark paid" on bills and loan payments all use the same rule.

Not covered: the same purchase typed with a different amount (for example a tip added), or logged more than 3 hours apart.
Those show up as two entries; delete one, or tell me the pattern and I will widen the rule.

## Card receipts from payment gateways (Monri, CorvusPay)

Many Bosnian shops take card payments through a gateway that emails a receipt. These are picked up automatically:

| Sender | Covers |
|---|---|
| `ipg@monri.com` (Monri) | Korpa, Uniqa insurance, Moj BH Telecom top-ups, Entrio and OAC tickets, JYSK, OBI and other shops that use Monri |
| `no-reply@corvuspay.com` (CorvusPay) | CineStar and other CorvusPay shops |

Each approved BAM receipt becomes an expense with the shop's name, the time of payment and the card's last four digits.

| Receipt | Result |
|---|---|
| Approved, nothing logged yet | **Recorded** as an expense, labelled `online`. The category comes from your remembered corrections and keyword rules, then Claude. |
| Approved, and the same amount was already logged within 12 hours (by hand, bank SMS or a payment-order notice) | **Linked** to that entry: nothing is added twice. |
| Declined | Recorded for reference, no expense. |
| Same order twice | Ignored. |
| Foreign currency, refunds, other layouts | Skipped. Foreign-currency purchases (Apple, PayPal, Uber Eats) carry the real BAM amount only on the bank statement, so the statement import adds them. |

**Which account paid?** The receipt shows only the last four digits of the card. Tell the system once which card is
which: `select public.map_card('<household uuid>', '1234', 'Intesa');`. Until a card is mapped, the expense has no account;
the monthly statement import fills it in when it matches the same payment.

```sh
python3 scripts/statements/import_receipt.py --household <uuid> --sender ipg@monri.com --subject "<email subject>" < email_body.txt
```

In the automated run, Gmail is searched for `from:(ipg@monri.com OR no-reply@corvuspay.com)` over the last 3 days; each email goes
through `import_receipt.py` and the SQL is run. The summary lists new, linked and declined payments.

Other senders seen in the mailbox and what happens to them: Apple, PayPal, Stripe, Amazon, Netflix and Garmin charge in foreign
currency (statement import); Telemach, m:tel and BH Telecom bills go to the bills inbox; bank notices are covered above.

## Payment-order notices ("Obavjestenje o odobrenju naloga")

When you approve a payment in BBI (mBBI@bbi.ba) or Intesa (elba@intesasanpaolobanka.ba), the bank emails a notice with
the order number, time and amount. These arrive within minutes, days before the monthly statement, so they are the
earliest record of money leaving. They are imported like this:

| Notice | Result |
|---|---|
| Approved order | Recorded at once as an expense on that bank's account, named "Payment order <no>" (the email has no recipient), label `order`. |
| ...and a bill in the bills inbox has exactly the same amount | The bill is closed as paid and the expense takes the vendor's name. |
| ...and the monthly statement later has the matching transfer | The line links to the order (instead of being held for review as a duplicate) and the expense is renamed after the recipient. |
| Rejected order ("ne može biti izvršen") | Recorded, but creates no expense. Worth a look: the money did not move. |
| Same notice twice | Ignored. |

```sh
python3 scripts/statements/import_notice.py --household <uuid> --sender mBBI@bbi.ba < email_body.txt   # prints the SQL
```

In the automated run, step 1 also searches for these notices (subject "Obavjestenje o odobrenju naloga" and
"Obavijest o odbijenom nalogu", last 7 days), feeds each body to `import_notice.py`, and runs the SQL. A payment order that
is rejected is reported in the summary because it may mean a bill was not paid.

## Monthly bank statements (automatic import)

BBI and Intesa each email a PDF statement every month. The statement importer reads them, matches every line against
what you already logged, adds what is missing, and tells you whether the app agrees with the bank.

**What it does with each line**

| Line | Result |
|---|---|
| Same amount as something you logged within 3 days (same account, or an entry with no account) | **Matched**: linked, nothing added. An entry with no account gets the bank's account. |
| Not logged by anyone | **Imported** as an expense or income on the right account, labelled `bank`. Fees go to "Fees and interest". Other categories are filled by the app's memory, rules and Claude on the next sync. |
| Transfers (credit card repayments, payments to a person) and anything of 2,000 KM or more | **Held for review**: not added, so a 34,000 KM transfer cannot distort the month. Each is listed and can be imported or ignored. |
| Already imported before | Skipped. Importing the same statement twice does nothing. |

At the end it compares the bank's closing balance with the app's balance for that account on the same date and reports
the difference. The first time, add `--fix-balance` so the app's starting balance is aligned to the bank.

**Safety checks.** The parser refuses to produce SQL unless the statement adds up: every running balance, the closing
balance, the amount printed on each line (BBI), and the footer totals (BBI) all have to agree. If a bank changes its
layout the check fails loudly instead of importing wrong numbers.

**Run it by hand**
```sh
python3 scripts/statements/import_statement.py statement.pdf --check                      # verify only
python3 scripts/statements/import_statement.py statement.pdf --household <uuid> > import.sql   # then run import.sql
```
Run the SQL with the Supabase connector or the SQL editor. The import functions are admin-only; the app cannot call them.
Held lines are resolved with `select public.resolve_bank_line('<line id>', 'import');` (or `'ignore'`).

**Run it automatically (monthly, in this Claude project).** A scheduled task does these steps:
1. Search Gmail for statements from `izvodi@intesasanpaolobanka.ba` and `eizvodi@bbi.ba` from the last 35 days.
2. Download each PDF attachment (for Intesa the one named like the account number, not the "INFO letak").
3. `import_statement.py <pdf> --check`; stop and report if it says PROBLEMS.
4. `import_statement.py <pdf> --household <uuid>` and run the SQL with `execute_sql`.
5. Report: matched, imported, held (with the held lines), and the balance difference. Never print account numbers.

**Adding another bank or a credit card statement** means one more parser module (`scripts/statements/<bank>.py`) and a
synthetic fixture in `tests/fixtures`. Send one statement and the parser can be written the same way: header, rows,
and a check that the numbers add up.

**Privacy.** Statements and transactions stay in your Supabase project. The repository contains only code and invented
test data.
