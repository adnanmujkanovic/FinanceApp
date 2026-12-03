"""Card-payment receipts emailed by payment gateways: Monri (ipg@monri.com) and CorvusPay (no-reply@corvuspay.com).

Monri   "Plaćanje za Korpa | ✓ Odobrena | 44,40 BAM | 03.12.2026 · 09:28 | Vrsta plaćanja Visa | Pan •••• 1052 | ... Broj narudžbe 11291765"
Corvus  "... uplatu za trgovca *CineStar ...* ... Broj narudžbe: *X* Iznos transakcije: *53,56 BAM* Datum i vrijeme transakcije:
         *2026-11-29 11:11:58 +0100* ... Broj kartice: *470452xxxxxx0005*"

Only BAM receipts are returned. A foreign-currency receipt would need an exchange rate the email does not state; the bank
statement carries the real BAM amount, so those are left to the statement import.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime

from .notices import amount_fening


@dataclass
class CardPayment:
    gateway: str          # monri | corvuspay
    order_no: str
    merchant: str
    amount_fening: int
    at_local: str         # Europe/Sarajevo wall-clock, 'YYYY-MM-DDTHH:MM:SS'
    last4: str            # '' when the email has no card digits
    outcome: str          # approved | declined


def gateway_from_sender(sender: str) -> str | None:
    s = sender.lower()
    if "monri.com" in s:
        return "monri"
    if "corvuspay.com" in s:
        return "corvuspay"
    return None


def _merchant_from_subject(subject: str) -> str:
    m = re.match(r"^(.*?)\s+-\s+(?:Broj narud[žz]be|Order number)\b", subject.strip(), re.I)
    return m.group(1).strip() if m else ""


def _parse_monri_old_layout(subject: str, body: str) -> CardPayment | None:
    """Monri's earlier plain layout (until about mid-October):
    'Ime trgovca: Korpa / Broj narudžbe: N / Iznos: 135,00 BAM / Status transakcije: Odobrena /
     Datum i vrijeme transakcije: 09.10.2026 18:28 / Pan: xxxxxx-xxx-xxx-0005'."""
    merchant = re.search(r"Ime trgovca:\s*(.+)", body)
    order = re.search(r"Broj narud[žz]be:\s*([\w-]+)", body)
    amount = re.search(r"Iznos:\s*([\d.,]+)\s*BAM", body)
    status = re.search(r"Status transakcije:\s*(\w+)", body)
    when = re.search(r"Datum i vrijeme transakcije:\s*(\d{2}\.\d{2}\.\d{4})\s+(\d{2}:\d{2})", body)
    if not (merchant and order and amount and status and when):
        return None
    if re.match(r"Odobrena|Approved", status.group(1), re.I):
        outcome = "approved"
    elif re.match(r"Odbijena|Declined|Rejected", status.group(1), re.I):
        outcome = "declined"
    else:
        return None
    pan = re.search(r"Pan:\s*([xX\-\d*•]+)", body)
    last4 = re.sub(r"\D", "", pan.group(1))[-4:] if pan else ""
    at = datetime.strptime(f"{when.group(1)} {when.group(2)}", "%d.%m.%Y %H:%M").isoformat()
    return CardPayment("monri", order.group(1), merchant.group(1).strip(), amount_fening(amount.group(1)), at, last4, outcome)


def parse_monri(subject: str, body: str) -> CardPayment | None:
    if "Ime trgovca:" in body:
        return _parse_monri_old_layout(subject, body)
    amount = re.search(r"([\d.]+,\d{2}|[\d,]+\.\d{2}|\d+)\s*BAM", body)
    order = re.search(r"(?:Broj narud[žz]be|Order number)\s*[:|]?\s*([\w-]+)", body, re.I)
    if not (amount and order):
        return None
    merchant = (re.search(r"(?:Pla[ćc]anje za|Payment for)\s+(.+?)\s*\|", body, re.I) or [None, ""])[1].strip() \
        or _merchant_from_subject(subject)
    if re.search(r"Odbijena|Declined|Rejected|Neuspje", body, re.I) and not re.search(r"Odobrena|Approved", body, re.I):
        outcome = "declined"
    elif re.search(r"Odobrena|Approved", body, re.I):
        outcome = "approved"
    else:
        return None
    when = re.search(r"(\d{2}\.\d{2}\.\d{4})\s*[·•\-]\s*(\d{2}:\d{2})", body)
    if not when:
        return None
    at = datetime.strptime(f"{when.group(1)} {when.group(2)}", "%d.%m.%Y %H:%M").isoformat()
    pan = re.search(r"Pan\s*[•*xX.\s]*(\d{4})", body)
    return CardPayment("monri", order.group(1), merchant, amount_fening(amount.group(1)), at, pan.group(1) if pan else "", outcome)


def parse_corvus(body: str) -> CardPayment | None:
    if not re.search(r"Vrsta transakcije:\s*pla[ćc]anje", body, re.I):
        return None  # refunds and other transaction types are not purchases
    amount = re.search(r"Iznos transakcije:\s*\*?\s*([\d.,]+)\s*([A-Z]{3})", body)
    order = re.search(r"Broj narud[žz]be:\s*\*?([^*\s][^*]*?)\*?\s+(?:Iznos|Datum)", body)
    merchant = re.search(r"za trgovca\s*\*([^*]+)\*", body)
    when = re.search(r"Datum i vrijeme transakcije:\s*\*?\s*(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})", body)
    if not (amount and order and merchant and when) or amount.group(2) != "BAM":
        return None
    card = re.search(r"Broj kartice:\s*\*?([\dxX]+)", body)   # masked number such as 470452xxxxxx0005: keep the last four
    return CardPayment("corvuspay", order.group(1).strip(), re.sub(r"\s+", " ", merchant.group(1)).strip(),
                       amount_fening(amount.group(1)), f"{when.group(1)}T{when.group(2)}", card.group(1)[-4:] if card else "", "approved")


def parse_receipt(sender: str, subject: str, body: str) -> CardPayment | None:
    g = gateway_from_sender(sender)
    if g == "monri":
        return parse_monri(subject, body)
    if g == "corvuspay":
        return parse_corvus(body)
    return None
