#!/usr/bin/env python3
"""Rewrite expenses/expenses.csv from the Supabase `expenses_csv` view.

This is the plain-text mirror of the database: same columns the app exports, so threads that read
the file keep working. Run it from the Claude project's daily 23:00 task, or by hand:

    SUPABASE_URL=https://<project>.supabase.co SUPABASE_SERVICE_KEY=<service role key> \
        python3 scripts/mirror_csv.py

The service key bypasses row-level security, so it must live only in the task's secrets, never in
the iPhone app or the repo. (From a Claude session with the Supabase connector, running
`select * from expenses_csv` and writing the result in this format is equivalent.)
"""
import csv
import io
import json
import os
import sys
import urllib.request

COLUMNS = ["date", "item", "category", "amount_bam", "account", "member", "labels", "id", "updated_at"]
OUT = os.path.join(os.path.dirname(__file__), "..", "expenses", "expenses.csv")
PAGE = 1000


def rows_to_csv(rows):
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(COLUMNS)
    for r in rows:
        w.writerow([("" if r.get(c) is None else r[c]) for c in COLUMNS])
    return buf.getvalue()


def fetch_all(base, key):
    rows, offset = [], 0
    while True:
        url = f"{base}/rest/v1/expenses_csv?select={','.join(COLUMNS)}&order=date.asc,id.asc&limit={PAGE}&offset={offset}"
        req = urllib.request.Request(url, headers={"apikey": key, "Authorization": f"Bearer {key}"})
        with urllib.request.urlopen(req, timeout=30) as resp:
            page = json.load(resp)
        rows += page
        if len(page) < PAGE:
            return rows
        offset += PAGE


def main():
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SERVICE_KEY", "")
    if not base or not key:
        sys.exit("Set SUPABASE_URL and SUPABASE_SERVICE_KEY")
    text = rows_to_csv(fetch_all(base, key))
    tmp = OUT + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    os.replace(tmp, OUT)  # atomic: readers never see a half-written file
    print(f"wrote {text.count(chr(10)) - 1} rows to {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
