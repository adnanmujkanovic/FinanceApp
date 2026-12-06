from __future__ import annotations

import subprocess

from . import bbi, intesa
from .model import Statement


def pdf_to_text(path: str) -> str:
    return subprocess.run(["pdftotext", "-layout", path, "-"], check=True, capture_output=True, text=True).stdout


def parse_csv_text(text: str) -> Statement:
    from . import revolut
    return revolut.parse_text(text)


def parse_text(text: str) -> Statement:
    head = text[:4000]
    if head.lstrip("\ufeff").startswith('"Current Accounts Summaries"') or head.lstrip("\ufeff").startswith("Current Accounts Summaries"):
        return parse_csv_text(text)
    if "IZVOD (OBAVIJEST)" in head and "TEKUCI RACUN" in head:
        return intesa.parse_text(text)
    if "Izvod broj" in head and ("Potražuje" in head or "Duguje" in head):
        return bbi.parse_text(text)
    raise ValueError("Unrecognised statement layout (supported: Intesa current account, BBI)")


def parse_pdf(path: str) -> Statement:
    return parse_text(pdf_to_text(path))


def parse_file(path: str) -> Statement:
    """A statement from a PDF (BBI, Intesa) or a CSV (Revolut consolidated statement)."""
    if path.lower().endswith(".csv"):
        with open(path, encoding="utf-8-sig") as f:
            return parse_text(f.read())
    return parse_pdf(path)
