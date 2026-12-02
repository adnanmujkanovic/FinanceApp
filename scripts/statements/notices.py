"""Payment-order notices emailed by BBI (mBBI@bbi.ba) and Intesa (elba@intesasanpaolobanka.ba).

    "... Elba nalog br. 1031307, kreiran dana 02.12.2026 11:24:37, u iznosu od 560.00 BAM odobren."   (approved)
    "... nalog br. 998447 kreiran dana 26-NOV-26 u iznosu od 1107 BAM ne može biti izvršen."          (rejected)

An approved order is money leaving the account, usually days before the monthly statement shows it. The notice has no
recipient (only a login-protected link), so the expense is recorded as "Payment order <no>" and renamed when the
statement line for it arrives, or when it matches a bill waiting in the bills inbox.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime

APPROVED = re.compile(
    r"nalog\s+br\.\s*(\d+),?\s+kreiran\s+dana\s+(\d{2}\.\d{2}\.\d{4})\s+(\d{2}:\d{2}:\d{2}),?\s+u\s+iznosu\s+od\s+([\d.,]+)\s*BAM\s+odobren",
    re.I,
)
REJECTED = re.compile(
    r"nalog\s+br\.\s*(\d+),?\s+kreiran\s+dana\s+(\d{1,2}-[A-Za-z]{3}-\d{2,4})\s+u\s+iznosu\s+od\s+([\d.,]+)\s*BAM\s+ne\s+mo",
    re.I,
)
MONTHS = {m: i for i, m in enumerate(["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"], 1)}


@dataclass
class PaymentOrder:
    bank: str            # bbi | intesa
    order_no: str
    amount_fening: int
    created_local: str   # Europe/Sarajevo wall-clock time, 'YYYY-MM-DDTHH:MM:SS'
    outcome: str         # approved | rejected


def bank_from_sender(sender: str) -> str | None:
    s = sender.lower()
    if "bbi.ba" in s:
        return "bbi"
    if "intesasanpaolobanka" in s:
        return "intesa"
    return None


def amount_fening(raw: str) -> int:
    """'560.00' '120,00' '1107' '1.107,50' -> fening"""
    dec = re.search(r"[.,](\d{1,2})$", raw)
    if dec:
        whole = re.sub(r"[.,]", "", raw[: dec.start()])
        frac = dec.group(1).ljust(2, "0")
    else:
        whole, frac = re.sub(r"[.,]", "", raw), "00"
    return int(whole or 0) * 100 + int(frac)


def parse_notice(sender: str, body: str) -> PaymentOrder | None:
    bank = bank_from_sender(sender)
    if bank is None:
        return None
    m = APPROVED.search(body)
    if m:
        day = datetime.strptime(f"{m.group(2)} {m.group(3)}", "%d.%m.%Y %H:%M:%S")
        return PaymentOrder(bank, m.group(1), amount_fening(m.group(4)), day.isoformat(), "approved")
    m = REJECTED.search(body)
    if m:
        d, mon, y = m.group(2).split("-")
        year = int(y) + 2000 if len(y) == 2 else int(y)
        day = datetime(year, MONTHS[mon.upper()], int(d), 12, 0, 0)
        return PaymentOrder(bank, m.group(1), amount_fening(m.group(3)), day.isoformat(), "rejected")
    return None
