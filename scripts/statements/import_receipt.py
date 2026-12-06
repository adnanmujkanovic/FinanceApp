#!/usr/bin/env python3
"""Turn one card-payment receipt email (Monri or CorvusPay) into SQL.

    python3 scripts/statements/import_receipt.py --household <uuid> --sender ipg@monri.com --subject "Korpa - Broj narudžbe 1" < body.txt

Exit status 2 means the email is not a BAM card receipt (wrong sender, foreign currency, refund, other layout).
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from scripts.statements.receipts import parse_receipt  # noqa: E402


def q(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--household", required=True)
    ap.add_argument("--sender", required=True)
    ap.add_argument("--subject", default="")
    a = ap.parse_args()
    p = parse_receipt(a.sender, a.subject, sys.stdin.read())
    if p is None:
        print("-- not a BAM card receipt", file=sys.stderr)
        return 2
    print(f"select public.register_card_payment({q(a.household)}, {q(p.gateway)}, {q(p.order_no)}, {q(p.merchant)}, "
          f"{p.amount_fening}, {q(p.at_local)}::timestamp, {q(p.last4)}, {q(p.outcome)});")
    return 0


if __name__ == "__main__":
    sys.exit(main())
