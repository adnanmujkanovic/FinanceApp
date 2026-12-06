"""Intesa Sanpaolo Banka BiH: "IZVOD (OBAVIJEST) - TEKUCI RACUN" (pdftotext -layout)."""
from __future__ import annotations

import re
from datetime import date

from .model import Line, Statement, clean

ROW = re.compile(
    r"^\s*(\d{2}\.\d{2}\.\d{4})\s+(\d{2}\.\d{2}\.\d{4})\s+(-?[\d,]+\.\d{2})\s+(-?[\d,]+\.\d{2})\s+(-?[\d,]+\.\d{2})\s+(.*)$"
)
FOOTER = ("Intesa Sanpaolo Banka d.d. BiH", "Za sve reklamacije")
HEADER_WORDS = ("IZVOD (OBAVIJEST)", "Strana:", "Razdoblje:", "Broj racuna:", "Transakcijski racun:", "IBAN:", "Poslovnica:")


def d(s: str) -> date:
    dd, mm, yy = s.split(".")
    return date(int(yy), int(mm), int(dd))


def money(s: str) -> int:
    """'1,107.68' -> 110768 ; '-34,001.00' -> -3400100"""
    neg = s.strip().startswith("-")
    digits = re.sub(r"[^\d.]", "", s)
    whole, _, frac = digits.partition(".")
    v = int(whole or 0) * 100 + int((frac + "00")[:2])
    return -v if neg else v


def classify(desc: str) -> tuple[str, str]:
    """(merchant, kind) from the printed description."""
    low = desc.lower()
    if low.startswith("naknada") or low.startswith("provizija"):
        return clean(desc.split(" - ")[0]), "fee"
    if "revolut" in low:
        return "Revolut", "internal"      # topping up your own Revolut account is not spending
    if "prebacibanje na intesa" in low:
        return "From BBI", "internal"
    if low.startswith("transfer to"):
        return clean(desc)[:40], "transfer"   # a person: a human decides
    if "naplata po kred" in low:
        return "Credit card repayment", "internal"   # the card's own purchases are the spending
    m = re.match(r"kupovina (?:visa|mastercard|maestro)[\w ]*?karticom\s*-\s*(.+)$", desc, re.I)
    if m:
        name = re.sub(r"\s+\d{4,}$", "", clean(m.group(1)))  # drop a trailing terminal number
        return name, "purchase"
    if low.startswith("kupovina na pos"):
        return "POS purchase", "purchase"
    if "uplatioc" in low or "uplata na racun" in low or "prenos" in low:
        return clean(desc)[:40], "transfer"
    return clean(desc)[:40], "other"


def parse_text(text: str) -> Statement:
    head = text[:4000]
    period = re.search(r"Razdoblje:\s*(\d{2}\.\d{2}\.\d{4})\s*-\s*(\d{2}\.\d{2}\.\d{4})", head)
    opening = re.search(r"Prethodno stanje:\s*(-?[\d,]+\.\d{2})", head)
    closing = re.search(r"Konacno stanje:\s*(-?[\d,]+\.\d{2})", head)
    account = re.search(r"Transakcijski racun:\s*([\d\-]+)", head) or re.search(r"IBAN:\s*(\w+)", head)
    if not (period and opening and closing and account):
        raise ValueError("Not an Intesa current-account statement (header not found)")

    rows: list[dict] = []
    current = None
    for raw in text.splitlines():
        if any(f in raw for f in FOOTER):
            current = None
            continue
        m = ROW.match(raw)
        if m:
            current = {"booked": d(m.group(2)), "out": money(m.group(3)), "in": money(m.group(4)),
                       "bal": money(m.group(5)), "desc": [m.group(6)]}
            rows.append(current)
            continue
        stripped = raw.strip()
        if not stripped or any(w in raw for w in HEADER_WORDS) or stripped.startswith(("Datum", "naloga", "Redovno", "Dodatno", "Prethodno", "Konacno", "Raspolozivo", "Datum isteka")):
            if any(w in raw for w in HEADER_WORDS):
                current = None
            continue
        # a wrapped description: deeply indented text directly under a row
        if current is not None and len(raw) - len(raw.lstrip()) >= 60:
            current["desc"].append(stripped)

    st = Statement("intesa", account.group(1), d(period.group(1)), d(period.group(2)), money(opening.group(1)), money(closing.group(1)))
    for r in rows:
        desc = clean(" ".join(r["desc"]))
        merchant, kind = classify(desc)
        amount = r["in"] - r["out"]          # a negative "Isplata" is a reversal and comes out positive
        if amount > 0 and kind in ("purchase", "other"):
            kind = "income" if kind == "other" else "purchase"
        st.lines.append(Line(r["booked"], amount, desc, merchant, kind, r["bal"]))
    return st
