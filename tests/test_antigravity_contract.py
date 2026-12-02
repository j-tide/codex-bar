import json
import unittest
from pathlib import Path


FIXTURES = Path(__file__).resolve().parents[1] / "codexBarTests" / "Fixtures" / "Antigravity"


class AntigravityContractTests(unittest.TestCase):
    def test_manager_selection_only_identifies_managed_account(self):
        catalog = json.loads((FIXTURES / "manager-selection.json").read_text())
        selected = [item["id"] for item in catalog["accounts"] if item["is_current"]]
        self.assertEqual(selected, [catalog["current_account_id"]])
        self.assertNotIn("desktop_account_id", catalog)
        self.assertNotIn("desktop_verified_at", catalog)

    def test_available_buckets_keep_fraction_and_window_separate(self):
        quota = json.loads((FIXTURES / "group-quota.json").read_text())
        first, second = quota["quota_groups"]
        self.assertEqual([(row["window"], row["remaining_fraction"]) for row in first["buckets"]],
                         [("5h", 0.62), ("weekly", 0.81)])
        self.assertEqual(len(second["buckets"]), 1)
        self.assertEqual(second["buckets"][0]["remaining_fraction"], 0)
        self.assertEqual(quota["models"][0]["percentage"], 62)


if __name__ == "__main__":
    unittest.main()
