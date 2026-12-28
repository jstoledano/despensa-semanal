#!/usr/bin/env python3
import copy
import json
import os
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import extract_cartera as extractor
import validate_cartera as validator


class CarteraInventoryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inventory = json.loads((HERE / "cartera_inventory.json").read_text(encoding="utf-8"))

    def test_inventory_passes_validation(self):
        errors, checks = validator.validate_inventory(self.inventory)
        self.assertEqual(errors, [])
        self.assertEqual(len(checks), 13)

    def test_null_entity_guidance_requires_food_group(self):
        mutated = copy.deepcopy(self.inventory)
        for occurrence in mutated["occurrences"]:
            if occurrence["id"] == "occ-p40-0001":
                occurrence["context"].pop("food_group", None)
                break
        errors, _ = validator.validate_inventory(mutated)
        self.assertTrue(any("occ-p40-0001" in error for error in errors))

    def test_tampered_coverage_is_rejected(self):
        mutated = copy.deepcopy(self.inventory)
        mutated["coverage"]["occurrences_total"] += 1
        mutated["coverage"]["page_audit"]["16"]["parsed_blocks"] = 0
        errors, _ = validator.validate_inventory(mutated)
        self.assertTrue(any("coverage.occurrences_total" in error for error in errors))
        self.assertTrue(any("page 16" in error for error in errors))

    def test_quantity_and_key_helpers(self):
        half = extractor.parse_quantity_text("1/2 taza")
        self.assertEqual((half["kind"], half["amount"], half["unit"]), ("exact", 0.5, "taza"))
        self.assertEqual(extractor.parse_quantity_text("al gusto")["kind"], "to_taste")
        self.assertEqual(validator.norm_key("Plátano ½"), "platano 1/2")

    def test_pdf_rebuild_is_deterministic_when_configured(self):
        pdf = os.environ.get("CARTERA_PDF")
        if not pdf:
            self.skipTest("CARTERA_PDF not set")
        rebuilt = extractor.build_inventory(Path(pdf))
        expected = json.dumps(rebuilt, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
        self.assertEqual(expected, (HERE / "cartera_inventory.json").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
