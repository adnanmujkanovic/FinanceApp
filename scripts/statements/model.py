"""Bank statement data model shared by the per-bank parsers."""
from __future__ import annotations

import json
import re
from dataclasses import asdict, dataclass, field
from datetime import date


@dataclass
class Line:
    booked_on: date            # the transaction date (when the purchase happened), not the processing date
    amount_fening: int         # signed: negative = money out, positive = money in
    description: str           # full text as printed, whitespace collapsed
    merchant: str              # short cleaned name suitable as an expense item ("" if none)
    kind: str                  # purchase | fee | transfer | income | other
    balance_after_fening: int


@dataclass
class Statement:
    bank: str                  # "intesa" | "bbi"
    account_ref: str           # account / IBAN number as printed
    period_start: date
    period_end: date
    opening_fening: int
    closing_fening: int
    lines: list[Line] = field(default_factory=list)
    # Problems a parser found while reading (for example a printed amount that disagrees with the balance change).
    parse_problems: list[str] = field(default_factory=list)
    # True when the parser already checked each account's own running balance (a statement covering several accounts
    # has no single balance chain, so chain_problems() reports only what the parser found).
    verified_per_account: bool = False

    def source_ref(self) -> str:
        """Stable id for this statement so importing the same PDF twice is a no-op."""
        return f"{self.bank}:{self.account_ref}:{self.period_start.isoformat()}:{self.period_end.isoformat()}"

    def chain_problems(self) -> list[str]:
        """Checks that opening + every line = the printed balance after each line, and = closing at the end."""
        problems = list(self.parse_problems)
        if self.verified_per_account:
            return problems
        bal = self.opening_fening
        for i, ln in enumerate(self.lines, 1):
            bal += ln.amount_fening
            if bal != ln.balance_after_fening:
                problems.append(f"line {i}: running balance {bal} != printed {ln.balance_after_fening}")
                bal = ln.balance_after_fening  # resync so one bad line is not reported 100 times
        if bal != self.closing_fening:
            problems.append(f"final balance {bal} != closing {self.closing_fening}")
        return problems

    def to_json(self) -> str:
        d = asdict(self)
        d["period_start"] = self.period_start.isoformat()
        d["period_end"] = self.period_end.isoformat()
        d["source_ref"] = self.source_ref()
        for ln, src in zip(d["lines"], self.lines):
            ln["booked_on"] = src.booked_on.isoformat()
        return json.dumps(d, ensure_ascii=False)


def clean(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()
