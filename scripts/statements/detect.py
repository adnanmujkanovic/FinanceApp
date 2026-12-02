from __future__ import annotations

import subprocess

from . import bbi, intesa
from .model import Statement


def pdf_to_text(path: str) -> str:
    return subprocess.run(["pdftotext", "-layout", path, "-"], check=True, capture_output=True, text=True).stdout


def parse_text(text: str) -> Statement:
    head = text[:4000]
    if "IZVOD (OBAVIJEST)" in head and "TEKUCI RACUN" in head:
        return intesa.parse_text(text)
    if "Izvod broj" in head and ("Potražuje" in head or "Duguje" in head):
        return bbi.parse_text(text)
    raise ValueError("Unrecognised statement layout (supported: Intesa current account, BBI)")


def parse_pdf(path: str) -> Statement:
    return parse_text(pdf_to_text(path))
