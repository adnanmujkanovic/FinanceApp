"""Bosna Bank International: "Izvod broj N" (pdftotext -layout)."""
from __future__ import annotations

import re
from datetime import date

from .model import Line, Statement, clean

ENTRY = re.compile(r"^\s*(\d+)\.\s+(\d{2}\.\d{2}\.\d{4})\s+(.*)$")
# A balance can be negative on an overdraft account; accept the minus before or after the digits.
AMOUNT = re.compile(r"(?<![\d.,])-?\d{1,3}(?:\.\d{3})*,\d{2}-?")
PAGE_NOISE = re.compile(
    r"(Strana \d+ od \d+|Štampano|IZVOD BROJ|^\s*\d{1,2}\.\d{1,2}\.\d{4}\s+\d{1,2}:\d{2}:\d{2}\s*$|^\s*\d{2}\.\d{2}\.\d{4}\.\s*[–-]\s*\d{2}\.\d{2}\.\d{4}\.?\s*$)"
)


def d(s: str) -> date:
    dd, mm, yy = s.rstrip(".").split(".")
    return date(int(yy), int(mm), int(dd))


def money(s: str) -> int:
    """'3.910,51' -> 391051 ; '-2.316,32' or '2.316,32-' -> -231632"""
    s = s.strip()
    neg = s.startswith("-") or s.endswith("-")
    whole, frac = s.strip("-").replace(".", "").split(",")
    v = int(whole) * 100 + int(frac)
    return -v if neg else v


def classify(desc: str) -> tuple[str, str]:
    low = desc.lower()
    if low.startswith(("naknada", "provizija")):
        return clean(desc.split(";")[0])[:40], "fee"
    merchant = clean(desc.split(";")[0])[:40]
    if "revolut" in low:
        return "Revolut", "transfer"      # topping up your own Revolut account is not spending
    if any(k in low for k in ("uplata", "isplata", "prenos", "doznaka", "nalog")):
        return merchant, "transfer"
    return merchant, "purchase"


def parse_text(text: str) -> Statement:
    head = text[:3000]
    period = re.search(r"Od:\s*(\d{2}\.\d{2}\.\d{4})\.?\s*-\s*(\d{2}\.\d{2}\.\d{4})", head)
    account = re.search(r"Ra[cč]un\s+(\d{10,})", head)
    opening = re.search(r"Prethodno stanje:\s*(-?[\d.]+,\d{2}-?)", text)
    closing = re.search(r"Novo stanje:\s*(-?[\d.]+,\d{2}-?)", text)
    if not (period and account and opening and closing):
        raise ValueError("Not a BBI statement (header not found)")

    entries: list[dict] = []
    current = None
    in_description = False
    for raw in text.splitlines():
        if "UKUPNO ZA" in raw:
            break
        m = ENTRY.match(raw)
        if m:
            nums = AMOUNT.findall(m.group(3))
            if len(nums) >= 2:
                current = {"no": m.group(1), "booked": d(m.group(2)), "printed": abs(money(nums[0])),
                           "bal": money(nums[-1]), "desc": []}
                entries.append(current)
                in_description = True
                continue
        if current is None or PAGE_NOISE.search(raw):
            continue
        s = raw.strip()
        if not s:
            continue
        if s.startswith("Poziv za reklamaciju") or s.startswith("Datum obrade"):
            in_description = False
            continue
        if in_description:
            current["desc"].append(s)

    st = Statement("bbi", account.group(1), d(period.group(1)), d(period.group(2)), money(opening.group(1)), money(closing.group(1)))
    prev = st.opening_fening
    for e in entries:
        # The sign comes from the running balance: the printed amount is always positive.
        amount = e["bal"] - prev
        # Independent check: the amount printed on the line must equal the change in balance (in size).
        if abs(amount) != e["printed"]:
            st.parse_problems.append(f"entry {e['no']}: printed amount {e['printed']} but balance moved {amount}")
        prev = e["bal"]
        desc = clean(" ".join(e["desc"]))
        merchant, kind = classify(desc)
        if amount > 0 and kind == "purchase":
            kind = "income"
        st.lines.append(Line(e["booked"], amount, desc, merchant, kind, e["bal"]))

    # The statement's own footer totals ("Ukupno uplata: N <sum>" = payments out, "Ukupno isplata: N <sum>" = money in,
    # from the bank's point of view) must agree with what was parsed.
    out = [-l.amount_fening for l in st.lines if l.amount_fening < 0]
    inc = [l.amount_fening for l in st.lines if l.amount_fening > 0]
    for label, lines in (("uplata", out), ("isplata", inc)):
        m = re.search(r"Ukupno " + label + r":\s*(\d+)\s+(-?[\d.]+,\d{2})", text)
        if m and (int(m.group(1)) != len(lines) or money(m.group(2)) != sum(lines)):
            st.parse_problems.append(
                f"footer says {m.group(1)} lines / {m.group(2)} for '{label}', parsed {len(lines)} / {sum(lines) / 100:.2f}")
    return st
