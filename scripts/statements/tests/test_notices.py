import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", ".."))
from scripts.statements.notices import amount_fening, parse_notice  # noqa: E402

# Wording copied from the real notices; order numbers, amounts and times here are invented.
BBI_OK = ("Poštovana/i,\nobavještavamo Vas da je Vaš Elba nalog br. 1000001, kreiran dana 02.12.2026 11:24:37, "
          "u iznosu od 560.00 BAM odobren.\nLink na adresu za provjeru uplatnice je sljedeći:\nhttps://example.invalid/x")
INTESA_OK = ("Poštovani,\n\nobavještavamo Vas da je Vaš Elba nalog br. 15000002, kreiran dana 30.11.2026 09:05:13, "
             "u iznosu od 120,00 BAM odobren.\n\nDear client,\n\nwe have to notice You that Your electronic payment order no. 15000002 "
             "created at 30.11.2026 09:05:13 in amount of 120,00 BAM has been approved.")
BBI_REJECTED = ("Poštovani,\n\nObavještavamo Vas da Vaš nalog br. 900003 kreiran dana 26-NOV-26 u iznosu od 1107 BAM "
                "ne može biti izvršen.\n\nRazlog odbijanja naloga je :\n\n<s4>.")


class NoticeTests(unittest.TestCase):
    def test_amounts(self):
        self.assertEqual(amount_fening("560.00"), 56000)
        self.assertEqual(amount_fening("120,00"), 12000)
        self.assertEqual(amount_fening("1107"), 110700)
        self.assertEqual(amount_fening("1.107,50"), 110750)
        self.assertEqual(amount_fening("12.5"), 1250)

    def test_bbi_approved(self):
        o = parse_notice("mBBI@bbi.ba", BBI_OK)
        self.assertEqual((o.bank, o.order_no, o.amount_fening, o.outcome), ("bbi", "1000001", 56000, "approved"))
        self.assertEqual(o.created_local, "2026-12-02T11:24:37")

    def test_intesa_approved(self):
        o = parse_notice("elba@intesasanpaolobanka.ba", INTESA_OK)
        self.assertEqual((o.bank, o.order_no, o.amount_fening, o.outcome), ("intesa", "15000002", 12000, "approved"))
        self.assertEqual(o.created_local, "2026-11-30T09:05:13")

    def test_rejected(self):
        o = parse_notice("mBBI@bbi.ba", BBI_REJECTED)
        self.assertEqual((o.order_no, o.amount_fening, o.outcome), ("900003", 110700, "rejected"))
        self.assertEqual(o.created_local[:10], "2026-11-26")

    def test_unrelated_or_unknown_sender(self):
        self.assertIsNone(parse_notice("mBBI@bbi.ba", "Obavijest o izmjenama Opcih uslova poslovanja"))
        self.assertIsNone(parse_notice("someone@example.com", BBI_OK))

    def test_cli_prints_sql_and_rejects_other_mail(self):
        root = os.path.join(os.path.dirname(__file__), "..", "..", "..")
        ok = subprocess.run([sys.executable, "scripts/statements/import_notice.py", "--household", "h", "--sender", "mBBI@bbi.ba"],
                            input=BBI_OK, capture_output=True, text=True, cwd=root)
        self.assertEqual(ok.returncode, 0)
        self.assertIn("register_payment_order('h', 'bbi', '1000001', 56000, '2026-12-02T11:24:37'::timestamp, 'approved')", ok.stdout)
        no = subprocess.run([sys.executable, "scripts/statements/import_notice.py", "--household", "h", "--sender", "mBBI@bbi.ba"],
                            input="hello", capture_output=True, text=True, cwd=root)
        self.assertEqual(no.returncode, 2)


if __name__ == "__main__":
    unittest.main()
