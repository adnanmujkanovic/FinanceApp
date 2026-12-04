#!/usr/bin/env python3
"""Turn a bank statement into the SQL that imports it: a BBI or Intesa PDF, or a Revolut consolidated statement (CSV).

    python3 scripts/statements/import_statement.py statement.pdf --check
    python3 scripts/statements/import_statement.py statement.pdf --household <uuid> > import.sql
    python3 scripts/statements/import_statement.py revolut.csv --household <uuid> --investments > investments.sql

--check parses the PDF, verifies that every running balance and the closing balance add up, and prints a summary
(no transactions). Without it the tool prints one `select public.import_bank_statement(...)` statement. Run that SQL
with the Supabase connector (execute_sql) or the SQL editor. Importing the same statement twice does nothing.
It refuses to print SQL for a statement whose balances do not add up, because that means the PDF was misread.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from scripts.statements import detect  # noqa: E402


def print_investments(a) -> int:
    import json
    from scripts.statements import revolut
    if not a.household:
        print("-- --household is required", file=sys.stderr)
        return 2
    with open(a.pdf, encoding="utf-8-sig") as f:
        inv = revolut.parse_investments(f.read())
    if not inv["snapshots"]:
        print("-- no investment section found in this file", file=sys.stderr)
        return 2
    payload = json.dumps(inv, ensure_ascii=False)
    if "$inv$" in payload:
        print("-- refusing: text contains the SQL quote tag", file=sys.stderr)
        return 1
    print(f"select public.import_investments('{a.household}', $inv${payload}$inv$::jsonb);")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pdf")
    ap.add_argument("--household", help="household uuid (required unless --check)")
    ap.add_argument("--check", action="store_true", help="parse and verify only")
    ap.add_argument("--investments", action="store_true", help="Revolut CSV only: print the SQL for the portfolio (holdings, value) instead of the account")
    ap.add_argument("--review-threshold", type=float, default=2000.0, help="KM; larger lines are held for review")
    ap.add_argument("--fix-balance", action="store_true", help="move the account's opening balance to agree with the bank")
    a = ap.parse_args()

    if a.investments:
        return print_investments(a)
    st = detect.parse_file(a.pdf)
    problems = st.chain_problems()

    if a.check:
        kinds = {}
        for ln in st.lines:
            kinds[ln.kind] = kinds.get(ln.kind, 0) + 1
        print(f"bank={st.bank} account={st.account_ref} period={st.period_start}..{st.period_end}")
        print(f"opening={st.opening_fening / 100:.2f} closing={st.closing_fening / 100:.2f} lines={len(st.lines)} kinds={kinds}")
        print("balances add up" if not problems else "PROBLEMS: " + "; ".join(problems[:5]))
        return 0 if not problems else 1

    if problems:
        print("-- refusing to import: balances do not add up: " + "; ".join(problems[:3]), file=sys.stderr)
        return 1
    if not a.household:
        ap.error("--household is required")
    if "$stmt$" in st.to_json():
        print("-- refusing: statement text contains the SQL quote tag", file=sys.stderr)
        return 1
    threshold = int(round(a.review_threshold * 100))
    print(f"select public.import_bank_statement('{a.household}', $stmt${st.to_json()}$stmt$::jsonb, {threshold}, {'true' if a.fix_balance else 'false'});")
    return 0


if __name__ == "__main__":
    sys.exit(main())
