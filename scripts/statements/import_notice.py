#!/usr/bin/env python3
"""Turn one payment-order notice email into SQL.

    python3 scripts/statements/import_notice.py --household <uuid> --sender mBBI@bbi.ba < body.txt

Reads the email body on stdin and prints one `select public.register_payment_order(...)` statement, or exits with
status 2 if the email is not a payment-order notice. Registering the same order twice does nothing.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from scripts.statements.notices import parse_notice  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--household", required=True)
    ap.add_argument("--sender", required=True, help="the email's From address (decides the bank)")
    a = ap.parse_args()
    order = parse_notice(a.sender, sys.stdin.read())
    if order is None:
        print("-- not a payment-order notice", file=sys.stderr)
        return 2
    print(
        f"select public.register_payment_order('{a.household}', '{order.bank}', '{order.order_no}', "
        f"{order.amount_fening}, '{order.created_local}'::timestamp, '{order.outcome}');"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
