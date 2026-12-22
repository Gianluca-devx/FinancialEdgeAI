"""The pure rules of the Snapshot live-check draw (Scripts/snapshot_live_draw.py), on made-up data."""

import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))

import snapshot_live_draw as draw  # noqa: E402


def submissions(forms, sic=""):
    return {"sic": sic, "filings": {"recent": {"form": forms}}}


class LatestAnnualFormTests(unittest.TestCase):
    def test_first_annual_form_wins(self):
        self.assertEqual(draw.latest_annual_form(submissions(["8-K", "10-Q", "10-K", "20-F"])), "10-K")
        self.assertEqual(draw.latest_annual_form(submissions(["6-K", "20-F/A", "10-K"])), "20-F")
        self.assertEqual(draw.latest_annual_form(submissions(["10-KT/A"])), "10-K")

    def test_no_annual_form(self):
        self.assertIsNone(draw.latest_annual_form(submissions(["8-K", "N-CSR"])))
        self.assertIsNone(draw.latest_annual_form({}))


class ClassifyTopTests(unittest.TestCase):
    def test_groups(self):
        self.assertEqual(draw.classify_top(submissions(["20-F"])), {"20-F"})
        self.assertEqual(draw.classify_top(submissions(["10-K"], sic="6022")), {"bank"})
        self.assertEqual(draw.classify_top(submissions(["10-K"], sic="6331")), {"insurer"})

    def test_a_bank_without_a_10k_is_not_a_bank(self):
        self.assertEqual(draw.classify_top(submissions(["20-F"], sic="6021")), {"20-F"})
        self.assertEqual(draw.classify_top(submissions(["8-K"], sic="6021")), set())


class SteppedTests(unittest.TestCase):
    def test_rows_wrap_and_visit_each_once(self):
        rows = list(draw.stepped_rows(10, start=7, step=3))
        self.assertEqual(rows[:4], [7, 0, 3, 6])
        self.assertEqual(sorted(rows), list(range(10)))  # a step coprime with the count reaches every row

    def test_rows_never_repeat(self):
        rows = list(draw.stepped_rows(10, start=7, step=4))
        self.assertEqual(rows, [7, 1, 5, 9, 3])  # a step sharing a factor reaches a subset, each row once

    def test_groups(self):
        self.assertEqual(draw.stepped_group("Nasdaq"), "nasdaq-nyse")
        self.assertEqual(draw.stepped_group("NYSE"), "nasdaq-nyse")
        self.assertEqual(draw.stepped_group("OTC"), "otc")
        self.assertIsNone(draw.stepped_group(None))
        self.assertIsNone(draw.stepped_group("CBOE"))


class SearchHitTests(unittest.TestCase):
    def hit(self, cik, date, adsh, form="10-K", file_type="10-K"):
        return {"_source": {"ciks": [f"{cik:010d}"], "file_date": date, "adsh": adsh, "form": form,
                            "file_type": file_type}}

    def test_newest_main_document_not_yet_drawn(self):
        hits = [self.hit(11, "2026-01-05", "a"), self.hit(22, "2026-03-01", "b"),
                self.hit(33, "2026-04-01", "c", file_type="EX-13"), self.hit(44, "2026-02-01", "d", form="10-K/A")]
        self.assertEqual(draw.first_search_hit(hits, drawn={}), 22)
        self.assertEqual(draw.first_search_hit(hits, drawn={22: ["otc"]}), 11)
        self.assertIsNone(draw.first_search_hit(hits, drawn={22: [], 11: []}))


if __name__ == "__main__":
    unittest.main()
