import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", ".."))
from scripts.statements.receipts import parse_receipt  # noqa: E402

# Wording copied from real receipts; merchants, numbers and times here are invented.
MONRI = ("| |\n| Plaćanje za Test Shop | |\n| ✓ | Odobrena |\n\n44,40 BAM\n03.12.2026 · 09:28\n\n"
         "| Poštovani Test, Hvala vam. |\n| Vrsta plaćanja Visa | Pan •••• 1234 |\n| Broj autorizacije 111111 | ID trgovca (MID) 99 |\n"
         "| Broj rata Jednokratno | Odgoda plaćanja – |\n| Broj narudžbe 5550001 |\n| Lijep pozdrav, Monri Payments |")
MONRI_EN = MONRI.replace("Plaćanje za", "Payment for").replace("Odobrena", "Approved").replace("Broj narudžbe", "Order number")
MONRI_DECLINED = MONRI.replace("Odobrena", "Odbijena")
CORVUS = ("| Poštovana/poštovani, ovo je automatska poruka. Zabilježili smo Vašu uplatu za trgovca *Test Cinema Sarajevo Web*, "
          "prodajno mjesto: *https://example.invalid*. *DETALJI TRANSAKCIJE* Vrsta transakcije: plaćanje Broj narudžbe: *ABC1-999* "
          "Iznos transakcije: *53,56 BAM* Datum i vrijeme transakcije: *2026-11-29 11:11:58 +0100* Košarica: *Ticket(s)* "
          "Broj autorizacije: *001884* Vrsta kartice: *VISA* Broj kartice: *470452xxxxxx0005* Uvjeti trgovca |")


MONRI_OLD = ("Poštovani Adnan,\nHvala vam na ukazanom povjerenju i korištenju Monrijeve usluge online plaćanja.\n"
             "Ime trgovca: Test Shop\nBroj narudžbe: 7770001\nIznos: 135,00 BAM\nStatus transakcije: Odobrena\n\n"
             "Datum i vrijeme transakcije: 09.10.2026 18:28\nVrsta plaćanja: Visa\nPan: xxxxxx-xxx-xxx-0005\nID trgovca (MID): 99\n")


class ReceiptTests(unittest.TestCase):
    def test_monri_older_layout(self):
        p = parse_receipt("ipg@monri.com", "Test Shop - Broj narudžbe 7770001", MONRI_OLD)
        self.assertEqual((p.order_no, p.merchant, p.amount_fening, p.last4, p.outcome), ("7770001", "Test Shop", 13500, "0005", "approved"))
        self.assertEqual(p.at_local, "2026-10-09T18:28:00")
        declined = parse_receipt("ipg@monri.com", "x", MONRI_OLD.replace("Odobrena", "Odbijena"))
        self.assertEqual(declined.outcome, "declined")

    def test_monri_approved(self):
        p = parse_receipt("ipg@monri.com", "Test Shop - Broj narudžbe 5550001", MONRI)
        self.assertEqual((p.gateway, p.order_no, p.merchant, p.amount_fening, p.last4, p.outcome),
                         ("monri", "5550001", "Test Shop", 4440, "1234", "approved"))
        self.assertEqual(p.at_local, "2026-12-03T09:28:00")

    def test_monri_english_variant(self):
        p = parse_receipt("ipg@monri.com", "Test Shop - Order number 5550001", MONRI_EN)
        self.assertEqual((p.merchant, p.amount_fening, p.outcome), ("Test Shop", 4440, "approved"))

    def test_monri_declined_is_reported_as_declined(self):
        self.assertEqual(parse_receipt("ipg@monri.com", "x - Broj narudžbe 1", MONRI_DECLINED).outcome, "declined")

    def test_monri_merchant_falls_back_to_subject(self):
        body = MONRI.replace("Plaćanje za Test Shop |", "")
        self.assertEqual(parse_receipt("ipg@monri.com", "Fallback Co - Broj narudžbe 5550001", body).merchant, "Fallback Co")

    def test_corvus(self):
        p = parse_receipt("no-reply@corvuspay.com", "Potvrda o uspješnom plaćanju", CORVUS)
        self.assertEqual((p.gateway, p.order_no, p.merchant, p.amount_fening, p.last4),
                         ("corvuspay", "ABC1-999", "Test Cinema Sarajevo Web", 5356, "0005"))
        self.assertEqual(p.at_local, "2026-11-29T11:11:58")

    def test_foreign_currency_and_refunds_are_skipped(self):
        self.assertIsNone(parse_receipt("no-reply@corvuspay.com", "", CORVUS.replace("53,56 BAM", "53,56 EUR")))
        self.assertIsNone(parse_receipt("no-reply@corvuspay.com", "", CORVUS.replace("plaćanje", "povrat")))

    def test_other_senders_and_layouts(self):
        self.assertIsNone(parse_receipt("news@example.com", "", MONRI))
        self.assertIsNone(parse_receipt("ipg@monri.com", "Provjera statusa narudžbe", "Order Status Check, nothing to see"))

    def test_cli_quotes_apostrophes(self):
        root = os.path.join(os.path.dirname(__file__), "..", "..", "..")
        body = MONRI.replace("Test Shop", "Mo'Shop")
        r = subprocess.run([sys.executable, "scripts/statements/import_receipt.py", "--household", "h", "--sender", "ipg@monri.com"],
                           input=body, capture_output=True, text=True, cwd=root)
        self.assertEqual(r.returncode, 0)
        self.assertIn("'Mo''Shop'", r.stdout)
        self.assertIn("4440, '2026-12-03T09:28:00'::timestamp, '1234', 'approved'", r.stdout)


if __name__ == "__main__":
    unittest.main()
