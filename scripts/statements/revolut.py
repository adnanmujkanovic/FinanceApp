"""Revolut "consolidated statement" CSV (Revolut app: Accounts -> Statement -> Consolidated, Excel/CSV).

The file holds, in order: account summaries, investment summaries, the current-account transaction tables (one per
account: EUR, USD, kids...), and the investment transaction tables (brokerage and robo-advisor).

Spending is kept in BAM. The bank prints a euro value for every line (even on the USD account), and the BAM is fixed to the
euro at 1.95583, so conversion is exact: no exchange-rate guess is needed.

Checks (every number must add up, or the parser reports a problem and nothing is imported):
  * each account: opening balance + every line = the printed running balance after each line = the closing balance;
  * the amount printed on a line equals the change in the running balance.
"""
from __future__ import annotations

import csv
import re
from datetime import date, datetime
from decimal import ROUND_HALF_UP, Decimal

from .model import Line, Statement, clean

BAM_PER_EUR = Decimal("1.95583")
PLATFORM = "revolut"


def bam_fening(eur_cents: int) -> int:
    return int((Decimal(eur_cents) * BAM_PER_EUR).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def cents(s: str) -> int | None:
    """'-€1,640.27' -> -164027 ; '$549.04' -> 54904 ; '€0.00' -> 0 ; '-' or '' -> None"""
    s = s.strip()
    if not s or s == "-":
        return None
    neg = "-" in s
    digits = re.sub(r"[^\d.]", "", s.replace(",", ""))
    if not digits:
        return None
    whole, _, frac = digits.partition(".")
    v = int(whole or 0) * 100 + int((frac + "00")[:2])
    return -v if neg else v


def parse_date(s: str) -> date:
    return datetime.strptime(s.strip().replace(" ", " "), "%b %d, %Y").date()


def _is_title(row: list[str]) -> bool:
    return bool(row) and bool(row[0].strip()) and not any(c.strip() for c in row[1:])


def classify(description: str, category: str) -> tuple[str, str]:
    """(merchant, kind). internal = money moving between the family's own accounts, never an expense or income."""
    d = clean(description)
    low = d.lower()
    cat = category.strip().lower()
    if cat in ("deposit", "exchange") or low.startswith(("to investment account", "to robo portfolio", "exchanged to")):
        return d, "internal"
    if low.startswith(("transfer to", "transfer from")):
        return d, "transfer"          # a person: could be family or a payment, so a human decides
    if cat == "refund":
        return d, "income"
    if re.search(r"\bfees?\b", low):
        return d, "fee"
    return d, "purchase"


def _account_summaries(rows: list[list[str]]) -> dict[str, tuple[int, int, int | None, int | None]]:
    """{'Personal Account (USD)': (opening_eur, closing_eur, opening_usd, closing_usd)} from the 'Deposit value' blocks.
    The USD columns are None for a euro-only account."""
    out: dict[str, tuple[int, int, int | None, int | None]] = {}
    i = 0
    while i < len(rows):
        if "Current Accounts Summaries" in rows[i][:1]:
            break
        i += 1
    title = None
    opening = closing = opening_usd = closing_usd = None
    for row in rows[i:]:
        if row and row[0].strip().startswith("Investment Services Summaries"):
            break
        if _is_title(row) and row[0].strip() not in ("Current account details", "Financial institution information", "Deposit value"):
            if title and opening is not None and closing is not None:
                out[title] = (opening, closing, opening_usd, closing_usd)
            title, opening, closing, opening_usd, closing_usd = row[0].strip(), None, None, None, None
        for j, cell in enumerate(row):
            if cell.strip() == "Opening balance" and j + 1 < len(row):
                opening = cents(row[j + 1])
                opening_usd = cents(row[j + 2]) if j + 2 < len(row) and "$" in row[j + 2] else None
            if cell.strip() == "Closing balance" and j + 1 < len(row):
                closing = cents(row[j + 1])
                closing_usd = cents(row[j + 2]) if j + 2 < len(row) and "$" in row[j + 2] else None
    if title and opening is not None and closing is not None:
        out[title] = (opening, closing, opening_usd, closing_usd)
    return out


def _transaction_tables(rows: list[list[str]]) -> dict[str, list[list[str]]]:
    """{'Personal Account (EUR)': [header, row, row...]} from 'Current Accounts Transaction Statements'."""
    start = next((i for i, r in enumerate(rows) if r and r[0].strip() == "Current Accounts Transaction Statements"), None)
    if start is None:
        return {}
    tables: dict[str, list[list[str]]] = {}
    title = None
    i = start + 1
    while i < len(rows):
        r = rows[i]
        if r and r[0].strip() == "Investment Services Transaction Statements":
            break
        if _is_title(r) and r[0].strip() not in ("Transaction statement", "---------"):
            title = r[0].strip()
        elif r and r[0].strip() == "Date" and title:
            table = [r]
            i += 1
            while i < len(rows) and rows[i] and rows[i][0].strip() not in ("Total", ""):
                table.append(rows[i])
                i += 1
            tables[title] = table
        i += 1
    return tables


def parse_text(text: str, period: tuple[date, date] | None = None, skip: tuple[str, ...] = ("Kids",)) -> Statement:
    rows = list(csv.reader(text.splitlines()))
    summaries = _account_summaries(rows)
    tables = _transaction_tables(rows)
    if not tables or not summaries:
        raise ValueError("Not a Revolut consolidated statement (account tables not found)")

    problems: list[str] = []
    lines: list[Line] = []
    opening_total = closing_total = 0
    skipped: list[str] = []

    for title, table in tables.items():
        if any(s.lower() in title.lower() for s in skip):
            skipped.append(title)
            continue
        if title not in summaries:
            problems.append(f"{title}: no opening/closing balance found")
            continue
        header = [h.strip() for h in table[0]]
        dual = header[3] == "Money in/out" and header[4] == "Money in/out"      # USD layout: EUR value first, then USD
        opening_eur, closing_eur, opening_usd, closing_usd = summaries[title]
        opening_total += opening_eur
        closing_total += closing_eur
        tag = "" if title.endswith("(EUR)") else f"[{title.split('(')[-1].rstrip(')')}] "

        # A dollar account's real balance is in dollars. The euro balance beside it is the same dollars at that day's
        # rate, so it drifts with the market: the chain is checked in dollars, and each line's euro value is what gets
        # converted to BAM. A euro-only account is checked in euro.
        chain_i = 4 if dual else 3                       # amount column used for the chain
        chain_bal_i = 6 if dual else 4                   # running-balance column used for the chain
        bal = opening_usd if dual and opening_usd is not None else opening_eur
        end = closing_usd if dual and closing_usd is not None else closing_eur
        for n, r in enumerate(table[1:], 1):
            chain_amount = cents(r[chain_i])
            chain_printed = cents(r[chain_bal_i])
            eur_amount = cents(r[3])
            eur_balance = cents(r[5] if dual else r[4])
            if None in (chain_amount, chain_printed, eur_amount, eur_balance):
                problems.append(f"{title} line {n}: unreadable amount or balance")
                continue
            bal += chain_amount
            if bal != chain_printed:
                problems.append(f"{title} line {n}: running balance {bal} != printed {chain_printed}")
                bal = chain_printed
            merchant, kind = classify(r[1], r[2])
            if kind == "purchase" and eur_amount > 0:
                kind = "income"
            lines.append(Line(parse_date(r[0]), bam_fening(eur_amount), tag + clean(r[1]), merchant[:40], kind, bam_fening(eur_balance)))
        if bal != end:
            problems.append(f"{title}: final balance {bal} != closing {end}")

    if not lines:
        raise ValueError("No transactions found in the included accounts")
    if skipped:
        problems_note = ", ".join(skipped)  # informational only: not a problem
    lines.sort(key=lambda l: l.booked_on)
    start = period[0] if period else lines[0].booked_on
    end = period[1] if period else lines[-1].booked_on
    st = Statement(PLATFORM, PLATFORM, start, end, bam_fening(opening_total), bam_fening(closing_total), lines,
                   parse_problems=problems, verified_per_account=True)
    return st


# ---------------------------------------------------------------------------------------------------------------------
# Investments: what is held, what it cost, what it was worth at the statement date
# ---------------------------------------------------------------------------------------------------------------------

def _section_rows(rows: list[list[str]], first: str, stop: tuple[str, ...]) -> list[list[str]]:
    for i, r in enumerate(rows):
        if r and r[0].strip() == first:
            out = []
            for rr in rows[i + 1:]:
                if rr and rr[0].strip() in stop:
                    break
                out.append(rr)
            return out
    return []


def _table_after(block: list[list[str]], title: str) -> list[list[str]]:
    """Rows of the table whose heading row is `title` (header row skipped), up to the next blank row."""
    for i, r in enumerate(block):
        if r and r[0].strip().startswith(title):
            j = i + 2                       # skip heading and header
            body = []
            while j < len(block) and block[j] and block[j][0].strip():
                body.append(block[j])
                j += 1
            return body
    return []


def _block_value(rows: list[list[str]], start_marker: str, label: str) -> int | None:
    """First `label` value (EUR cents) after the row that starts with `start_marker`."""
    for i, r in enumerate(rows):
        if r and r[0].strip() == start_marker:
            for rr in rows[i:i + 40]:
                for j, cell in enumerate(rr):
                    if cell.strip() == label and j + 1 < len(rr):
                        return cents(rr[j + 1])
            break
    return None


def parse_investments(text: str) -> dict:
    rows = list(csv.reader(text.splitlines()))
    inv = next((i for i, r in enumerate(rows) if r and r[0].strip() == "Investment Services Transaction Statements"), None)
    if inv is None:
        return {"positions": [], "snapshots": []}
    tail = rows[inv:]
    robo_at = next((i for i, r in enumerate(tail) if r and r[0].strip() in ("Robo-Advisor", "Robo-advisor")), len(tail))
    parts = {"brokerage": tail[:robo_at], "robo": tail[robo_at:]}

    summ = rows[: inv]
    snapshots = []
    bro_idx = next((i for i, r in enumerate(summ) if r and r[0].strip() == "Brokerage account details"), None)
    robo_idx = next((i for i, r in enumerate(summ) if r and r[0].strip() == "Robo account details"), None)

    def snap(label: str, marker_idx: int | None, with_pnl_block: int | None) -> None:
        if marker_idx is None:
            return
        block = summ[marker_idx: marker_idx + 40]
        closing = None
        for r in block:
            for j, cell in enumerate(r):
                if cell.strip() == "Closing balance" and j + 1 < len(r) and closing is None:
                    closing = cents(r[j + 1])
        snapshots.append({"label": label, "value_eur_cents": closing})

    snap("brokerage", bro_idx, None)
    snap("robo", robo_idx, None)

    # realised profit and dividends per portfolio, as printed in the "Income from sale" / "Dividends received" blocks
    def printed(label_row: str, key: str, start: int) -> int | None:
        for r in summ[start:start + 12]:
            for j, cell in enumerate(r):
                if cell.strip() == key and j + 1 < len(r):
                    return cents(r[j + 1])
        return None

    for s in snapshots:
        start = next((i for i, r in enumerate(summ) if r and r[0].strip() == "Income from sale"
                      and ((s["label"] == "brokerage" and (robo_idx is None or i < robo_idx)) or (s["label"] == "robo" and robo_idx and i > summ.index(next(r for r in summ if r and r[0].strip() == "Robo-Advisor"), 0)))), None)
        s["realized_pnl_eur_cents"] = printed("", "Net PnL", start) if start is not None else None
        dstart = next((i for i, r in enumerate(summ) if r and r[0].strip() == "Dividends received"
                       and ((s["label"] == "brokerage" and (robo_idx is None or i < robo_idx)) or (s["label"] == "robo" and robo_idx and i > summ.index(next(r for r in summ if r and r[0].strip() == "Robo-Advisor"), 0)))), None)
        s["dividends_eur_cents"] = printed("", "Dividends", dstart) if dstart is not None else None

    bought: dict[str, dict] = {}
    names: dict[str, str] = {}
    dates: list[date] = []
    for label, block in parts.items():
        # purchases
        for i, r in enumerate(block):
            if r and r[0].strip() == "Other brokerage account transactions":
                header = [h.strip() for h in block[i + 1]]
                doubled = header[5] == "Gross value" and header[6] == "Gross value"
                j = i + 2
                while j < len(block) and block[j] and block[j][0].strip():
                    r2 = block[j]
                    j += 1
                    try:
                        d = parse_date(r2[0])
                    except ValueError:
                        continue
                    isin, qty = r2[2].strip(), Decimal(r2[3].strip())
                    gross = (cents(r2[6]) if doubled and cents(r2[6]) is not None else cents(r2[5]))
                    if gross is None:
                        continue
                    rec = bought.setdefault(isin, {"symbols": [], "units": Decimal(0), "cost": 0})
                    rec["symbols"].append(r2[1].strip())
                    rec["units"] += qty
                    rec["cost"] += abs(gross)
                    dates.append(d)
        # sales: units and the cost of what was sold
        for i, r in enumerate(block):
            if r and r[0].strip() == "Units which have been sold":
                j = i + 2
                while j < len(block) and block[j] and block[j][0].strip():
                    r2 = block[j]
                    j += 1
                    try:
                        parse_date(r2[0])
                    except ValueError:
                        continue
                    isin = r2[3].strip()
                    units = Decimal(r2[6].strip())
                    cost = cents(r2[10])
                    rec = bought.setdefault(isin, {"symbols": [], "units": Decimal(0), "cost": 0})
                    rec["units"] -= units
                    rec["cost"] -= abs(cost or 0)
                    desc = clean(r2[2].replace("&amp;", "&"))
                    sym = desc.split(" ")[-1]
                    rec["symbols"].append(sym)
                    names[isin] = desc[: -len(sym)].strip() if sym.isupper() or sym.isalnum() else desc

    # The same fund can be bought under one ISIN and sold under another, or carry two tickers (WELK / WEL7), so records
    # that share an ISIN or a ticker are one position.
    parent: dict[str, str] = {}

    def find(x: str) -> str:
        parent.setdefault(x, x)
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(a: str, b: str) -> None:
        parent[find(a)] = find(b)

    for isin, rec in bought.items():
        for sym in rec["symbols"]:
            union("isin:" + isin, "sym:" + sym)
    merged: dict[str, dict] = {}
    for isin, rec in bought.items():
        root = find("isin:" + isin)
        m = merged.setdefault(root, {"units": Decimal(0), "cost": 0, "symbols": [], "isins": [], "name": ""})
        m["units"] += rec["units"]
        m["cost"] += rec["cost"]
        m["symbols"] += rec["symbols"]
        m["isins"].append(isin)
        m["name"] = m["name"] or names.get(isin, "")

    positions = []
    for m in merged.values():
        if m["units"] <= Decimal("0.000001"):
            continue
        symbol = max(set(m["symbols"]), key=m["symbols"].count) if m["symbols"] else ""
        positions.append({"isin": m["isins"][0], "symbol": symbol, "name": m["name"] or symbol,
                          "units": str(m["units"].quantize(Decimal("0.00000001"))), "cost_eur_cents": max(0, m["cost"])})
    positions.sort(key=lambda p: -p["cost_eur_cents"])
    as_of = max(dates).isoformat() if dates else None
    return {"platform": PLATFORM, "as_of": as_of, "positions": positions, "snapshots": snapshots}
