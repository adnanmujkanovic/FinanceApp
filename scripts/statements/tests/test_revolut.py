import os
import subprocess
import sys
import unittest
from datetime import date

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", ".."))
from scripts.statements import detect, revolut  # noqa: E402

FIX = os.path.join(os.path.dirname(__file__), "fixtures", "revolut_synthetic.csv")


def text():
    with open(FIX, encoding="utf-8") as f:
        return f.read()


class RevolutAccountTests(unittest.TestCase):
    def setUp(self):
        self.st = detect.parse_text(text())

    def test_coffee_is_not_a_fee(self):
        from scripts.statements.revolut import classify
        self.assertEqual(classify("The Coffee Bean & Tea Leaf", "Merchant")[1], "purchase")
        self.assertEqual(classify("Card Delivery Fee", "Merchant")[1], "fee")

    def test_detected_as_revolut_and_every_account_adds_up(self):
        self.assertEqual(self.st.bank, "revolut")
        self.assertEqual(self.st.chain_problems(), [])

    def test_kids_account_is_left_out_and_lines_are_counted(self):
        # 6 euro-account lines + 2 dollar-account lines; the kids account is skipped
        self.assertEqual(len(self.st.lines), 8)

    def test_euro_is_converted_to_bam_at_the_fixed_rate(self):
        cafe = next(l for l in self.st.lines if l.merchant == "Test Cafe")
        self.assertEqual(cafe.amount_fening, -1076)          # 5.50 EUR * 1.95583 = 10.757 -> 10.76 KM
        self.assertEqual(revolut.bam_fening(100), 196)       # 1.00 EUR -> 1.96 KM
        self.assertEqual(revolut.bam_fening(-1000), -1956)

    def test_kinds(self):
        by = {l.merchant: l.kind for l in self.st.lines}
        self.assertEqual(by["Test Cafe"], "purchase")
        self.assertEqual(by["Card Delivery Fee"], "fee")
        self.assertEqual(by["Test Store"], "income")                 # a refund
        self.assertEqual(by["Top-up by *1111"], "internal")          # money moving between your own accounts
        self.assertEqual(by["To investment account"], "internal")
        self.assertEqual(by["Exchanged to USD"], "internal")
        self.assertEqual(by["Transfer to SOMEONE ELSE"], "transfer")  # a person: a human decides

    def test_dollar_account_chain_is_checked_in_dollars_not_drifting_euros(self):
        # The euro balance beside a dollar account moves with the exchange rate (50.00 - 20.00 shows as 30.40),
        # so a euro chain would wrongly fail. Only the dollar chain is exact.
        self.assertEqual(self.st.parse_problems, [])
        diner = next(l for l in self.st.lines if l.merchant == "Test Diner")
        self.assertEqual(diner.amount_fening, -3912)                 # the line's own euro value: 20.00 EUR
        self.assertTrue(diner.description.startswith("[USD] "))

    def test_misread_dollar_amount_is_caught(self):
        raw = text()
        self.assertIn("-$22.00", raw)
        broken = raw.replace("-$22.00", "-$21.00")
        self.assertTrue(any("USD" in p for p in detect.parse_text(broken).chain_problems()))

    def test_misread_euro_amount_is_caught(self):
        raw = text()
        self.assertIn("-€5.50", raw)
        self.assertTrue(detect.parse_text(raw.replace("-€5.50", "-€5.60", 1)).chain_problems())

    def test_period_comes_from_the_dates(self):
        self.assertEqual((self.st.period_start, self.st.period_end), (date(2026, 11, 1), date(2026, 11, 6)))


class RevolutInvestmentTests(unittest.TestCase):
    def setUp(self):
        self.inv = revolut.parse_investments(text())

    def test_open_positions_net_of_sales(self):
        by = {p["symbol"]: p for p in self.inv["positions"]}
        self.assertEqual(set(by), {"NVDA", "SLS"})                  # the Greece ETF is sold; the robo fund nets to zero
        self.assertEqual(by["NVDA"]["cost_eur_cents"], 49916)
        self.assertEqual(by["SLS"]["units"], "11.00000000")
        self.assertEqual(by["SLS"]["cost_eur_cents"], 4938 + 9830)

    def test_fund_bought_and_sold_under_different_isins_is_not_left_open(self):
        self.assertNotIn("TEMX", {p["symbol"] for p in self.inv["positions"]})

    def test_snapshots_use_the_printed_values(self):
        snap = {s["label"]: s for s in self.inv["snapshots"]}
        self.assertEqual(snap["brokerage"]["value_eur_cents"], 91339)
        self.assertEqual(snap["brokerage"]["realized_pnl_eur_cents"], -989)
        self.assertEqual(snap["brokerage"]["dividends_eur_cents"], 3)
        self.assertEqual(snap["robo"]["value_eur_cents"], 0)
        self.assertEqual(snap["robo"]["realized_pnl_eur_cents"], 229)

    def test_cli_prints_sql_and_checks(self):
        root = os.path.join(os.path.dirname(__file__), "..", "..", "..")
        r = subprocess.run([sys.executable, "scripts/statements/import_statement.py", FIX, "--check"],
                           capture_output=True, text=True, cwd=root)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("balances add up", r.stdout)
        r = subprocess.run([sys.executable, "scripts/statements/import_statement.py", FIX, "--household", "h", "--investments"],
                           capture_output=True, text=True, cwd=root)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("select public.import_investments('h', $inv$", r.stdout)


if __name__ == "__main__":
    unittest.main()
