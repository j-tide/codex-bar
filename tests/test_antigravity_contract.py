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


if __name__ == "__main__":
    unittest.main()
