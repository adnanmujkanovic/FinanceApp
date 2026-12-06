import os
import sys
import unittest
from datetime import date

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", ".."))
from scripts.statements import bbi, detect, intesa  # noqa: E402

FIX = os.path.join(os.path.dirname(__file__), "fixtures")


def read(name):
    with open(os.path.join(FIX, name), encoding="utf-8") as f:
        return f.read()


class IntesaTests(unittest.TestCase):
    def setUp(self):
        self.st = detect.parse_text(read("intesa_synthetic.txt"))

    def test_header(self):
        self.assertEqual(self.st.bank, "intesa")
        self.assertEqual(self.st.account_ref, "100-200-30000001-99")
        self.assertEqual((self.st.period_start, self.st.period_end), (date(2026, 11, 1), date(2026, 11, 30)))
        self.assertEqual(self.st.opening_fening, 5000)

    def test_chain_is_consistent(self):
        self.assertEqual(self.st.chain_problems(), [])
        self.assertEqual(len(self.st.lines), 8)

    def test_signs_and_reversals(self):
        amounts = [l.amount_fening for l in self.st.lines]
        self.assertEqual(amounts[0], -1250)       # purchase
        self.assertEqual(amounts[3], 800)         # negative "Isplata" is a reversal -> money in
        self.assertEqual(amounts[6], 150000)      # salary in

    def test_merchants_and_kinds(self):
        by = {l.description[:12]: l for l in self.st.lines}
        self.assertEqual(self.st.lines[0].merchant, "TEST SUPERMARKET")
        self.assertEqual(self.st.lines[0].kind, "purchase")
        self.assertEqual(self.st.lines[1].kind, "fee")
        self.assertEqual(self.st.lines[2].merchant, "POS purchase")
        self.assertEqual(self.st.lines[5].kind, "internal")       # credit card repayment: the card spending is the expense
        self.assertEqual(self.st.lines[7].kind, "transfer")       # explicit payment to a person
        self.assertEqual(self.st.lines[6].kind, "income")

    def test_wrapped_description_is_joined(self):
        self.assertIn("EXAMPLE COFFEE SHOP DOWNTOWN BRANCH", self.st.lines[4].description)

    def test_transaction_date_not_booking_date(self):
        self.assertEqual(self.st.lines[0].booked_on, date(2026, 11, 1))

    def test_broken_balance_is_detected(self):
        broken = read("intesa_synthetic.txt").replace("12.50", "12.60", 1)
        self.assertTrue(detect.parse_text(broken).chain_problems())


class BbiTests(unittest.TestCase):
    def setUp(self):
        self.st = detect.parse_text(read("bbi_synthetic.txt"))

    def test_header(self):
        self.assertEqual(self.st.bank, "bbi")
        self.assertEqual(self.st.account_ref, "9999999999999999")
        self.assertEqual((self.st.period_start, self.st.period_end), (date(2026, 10, 1), date(2026, 10, 31)))
        self.assertEqual(self.st.opening_fening, 100000)

    def test_chain_is_consistent_across_a_page_break(self):
        self.assertEqual(self.st.chain_problems(), [])
        self.assertEqual(len(self.st.lines), 5)

    def test_sign_comes_from_running_balance(self):
        self.assertEqual([l.amount_fening for l in self.st.lines], [-4500, -132, -2000, 25000, -350000])

    def test_merchants_and_kinds(self):
        self.assertEqual(self.st.lines[0].merchant, "TEST PHARMACY D.O.O.")
        self.assertEqual(self.st.lines[1].kind, "fee")
        self.assertEqual(self.st.lines[2].merchant, "EXAMPLE FUEL STATION")
        self.assertEqual(self.st.lines[3].kind, "income")
        self.assertEqual(self.st.lines[4].kind, "transfer")


    def test_footer_totals_must_agree(self):
        self.assertEqual(self.st.parse_problems, [])
        broken = read("bbi_synthetic.txt").replace("Ukupno uplata: 4", "Ukupno uplata: 5")
        self.assertTrue(any("footer" in p for p in detect.parse_text(broken).chain_problems()))

    def test_misread_amount_is_flagged(self):
        broken = read("bbi_synthetic.txt").replace("45,00", "46,00", 1)
        self.assertTrue(detect.parse_text(broken).chain_problems())


class DetectTests(unittest.TestCase):
    def test_unknown_layout_is_rejected(self):
        with self.assertRaises(ValueError):
            detect.parse_text("Some other document\nwith no statement markers")

    def test_json_has_source_ref_and_iso_dates(self):
        import json
        j = json.loads(detect.parse_text(read("bbi_synthetic.txt")).to_json())
        self.assertEqual(j["source_ref"], "bbi:9999999999999999:2026-10-01:2026-10-31")
        self.assertEqual(j["lines"][0]["booked_on"], "2026-09-29")
        self.assertEqual(j["period_end"], "2026-10-31")


if __name__ == "__main__":
    unittest.main()


class OwnAccountTests(unittest.TestCase):
    def test_bbi_moves_between_own_accounts_are_internal(self):
        from scripts.statements.bbi import classify
        for d in ("Prebacibanje na Intesa racun", "Prijenos sa racuna: 1413 (vl. ADNAN X)",
                  "EB 9 - prodaja strane valute preko WEB-a", "Uplata sredstava prenosom sa partije 1413, vlasnika ADNAN"):
            self.assertEqual(classify(d)[1], "internal", d)
        self.assertEqual(classify("EB 9 - provizija za prodaju strane valute preko WEB-a")[1], "fee")
        self.assertEqual(classify("Transfer to wife")[1], "transfer")
        self.assertEqual(classify("Naplata dospjelih obaveza trajnim nalogom")[1], "purchase")
        self.assertEqual(classify("Uplata vrtica")[1], "purchase")
        self.assertEqual(classify("KORPA 3DS; 71000; SARAJEVO")[1], "purchase")

    def test_intesa_internal_moves(self):
        from scripts.statements.intesa import classify
        self.assertEqual(classify("SVP-PREBACIBANJE NA INTESA RACUN")[1], "internal")
        self.assertEqual(classify("TRANSFER TO HUSBAND")[1], "transfer")
