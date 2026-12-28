#!/usr/bin/env python3
import json
import sys
import tempfile
import unittest
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import build_app_catalog as builder
import validate_cartera as validator


def quantity_signature_from_inventory(quantity):
    if quantity is None:
        return ("missing",)
    kind = quantity.get("kind")
    if kind == "exact":
        return ("exact", quantity.get("amount_fraction"), quantity.get("unit"))
    if kind == "to_taste":
        return ("to_taste",)
    return (kind,)


def quantity_signature_from_documentary_item(item):
    kind = item.get("kind")
    if kind == "exact":
        return ("exact", item.get("amount_fraction"), item.get("unit"))
    if kind == "to_taste":
        return ("to_taste",)
    return ("missing",)


def block_item_signature(occurrence_map, occurrence_ids, title_occurrence_id):
    items = [
        occurrence_map[occ_id]
        for occ_id in occurrence_ids
        if occurrence_map[occ_id]["record_type"] in ("menu_item", "menu_preparation")
        and occ_id != title_occurrence_id
    ]
    return tuple(
        sorted(
            (
                item["entity_id"],
                quantity_signature_from_inventory(item.get("quantity")),
            )
            for item in items
        )
    )


class BuildAppCatalogTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inventory = json.loads(
            (HERE / "cartera_inventory.json").read_text(encoding="utf-8")
        )
        cls.ingredients_doc, cls.recipes_doc, cls.documentary_doc = (
            builder.build_documents(HERE / "cartera_inventory.json")
        )
        cls.occurrences = {occ["id"]: occ for occ in cls.inventory["occurrences"]}
        cls.entities = cls.inventory["entities"]
        cls.documentary_by_entity = {
            entry["entity_id"]: entry for entry in cls.documentary_doc["entities"]
        }
        cls.ingredients_by_id = {
            item["id"]: item for item in cls.ingredients_doc["ingredients"]
        }
        cls.recipes_by_id = {
            item["id"]: item for item in cls.recipes_doc["recipes"]
        }

    def test_inventory_validates_and_expected_counts(self):
        errors, checks = validator.validate_inventory(self.inventory)
        self.assertEqual(errors, [])
        self.assertEqual(len(checks), 13)
        self.assertEqual(self.ingredients_doc["schema_version"], 1)
        self.assertEqual(self.recipes_doc["schema_version"], 1)
        self.assertEqual(self.ingredients_doc["catalog_version"], 2)
        self.assertEqual(self.recipes_doc["catalog_version"], 2)
        self.assertEqual(self.documentary_doc["catalog_version"], 2)
        self.assertEqual(len(self.documentary_doc["entities"]), 306)
        self.assertEqual(
            len(self.ingredients_doc["ingredients"]),
            136,
        )
        self.assertEqual(len(self.recipes_doc["recipes"]), 36)
        self.assertEqual(
            self.documentary_doc["app_counts"],
            {
                "ingredients_total": 136,
                "ingredients_approved_original": 14,
                "ingredients_new": 122,
                "recipes_total": 36,
                "recipes_approved_original": 5,
                "recipes_new": 31,
            },
        )
        self.assertEqual(
            self.documentary_doc["menu_block_summary"],
            {
                "menus_total": 28,
                "blocks_total": 213,
                "blocks_by_type": {
                    "component_group": 111,
                    "dish": 101,
                    "preparation": 1,
                },
                "unique_recipe_variants_total": 102,
                "variants_by_status": {
                    "approved": 5,
                    "operational": 31,
                    "pending": 66,
                },
            },
        )
        status_counts = Counter(
            entry["review_status"]
            for entry in self.documentary_doc["entities"]
        )
        self.assertEqual(
            status_counts,
            Counter({"pending_review": 150, "documentary_only": 138, "approved": 18}),
        )
        kind_counts = Counter(
            entry["kind"] for entry in self.documentary_doc["entities"]
        )
        self.assertEqual(
            kind_counts,
            Counter({"ingredient": 185, "dish": 88, "preparation": 21, "beverage": 12}),
        )

    def test_approved_originals_are_preserved_exactly(self):
        self.assertEqual(
            self.ingredients_doc["ingredients"][:14], builder.APPROVED_INGREDIENTS
        )
        self.assertEqual(
            self.recipes_doc["recipes"][:5], builder.APPROVED_RECIPES
        )
        self.assertTrue(
            {
                "chicken",
                "corn_tortilla",
                "egg",
                "egg_whites",
                "lettuce",
                "mushrooms",
                "oil",
                "olive_oil",
                "panela_cheese",
                "purslane",
                "red_rice",
                "tomato",
                "tuna",
                "zucchini_blossom",
            }.issubset(self.ingredients_by_id)
        )
        self.assertEqual(
            [recipe["id"] for recipe in self.recipes_doc["recipes"][:5]],
            [
                "chicken_with_purslane",
                "mexican_eggs",
                "mushroom_omelette",
                "tuna_salad",
                "zucchini_blossom_quesadillas",
            ],
        )
        for recipe in builder.APPROVED_RECIPES:
            self.assertEqual(
                next(
                    item
                    for item in self.recipes_doc["recipes"]
                    if item["id"] == recipe["id"]
                ),
                recipe,
            )

    def test_entity_reference_index_covers_all_entities(self):
        self.assertEqual(
            set(self.documentary_by_entity), set(self.entities)
        )
        for entity_id, entity in self.entities.items():
            entry = self.documentary_by_entity[entity_id]
            self.assertEqual(entry["kind"], entity["kind"])
            self.assertEqual(entry["name"], entity["canonical_name"])
            self.assertEqual(entry["source_labels"], entity["source_labels"])
            self.assertEqual(entry["ambiguity_ids"], sorted(entity["ambiguity_ids"]))
            self.assertEqual(entry["occurrence_refs"], entity["occ_refs"])
            self.assertTrue(
                entry["app_ids"] or entry["pending"],
                msg=f"No app link or pending reason for {entity_id}",
            )
            self.assertTrue(entry["pages_physical"], msg=f"No pages for {entity_id}")
            self.assertEqual(
                entry["pages_printed"],
                [
                    page - 1 if 2 <= page <= 45 else page
                    for page in entry["pages_physical"]
                ],
            )
            for app_id in entry["app_ids"]:
                if entry["app_kind"] in ("ingredient", "ingredient_recipe"):
                    if app_id in self.ingredients_by_id:
                        continue
                    self.assertIn(app_id, self.recipes_by_id)
                else:
                    self.assertIn(app_id, self.recipes_by_id)
            if entity["kind"] in ("ingredient", "preparation", "beverage"):
                self.assertTrue(
                    entry["quantities"],
                    msg=f"Missing original quantities for {entity_id}",
                )
            if entity["kind"] == "dish":
                self.assertTrue(
                    entry.get("recipe_variants"),
                    msg=f"Missing dish variants for {entity_id}",
                )

    def test_all_app_ids_and_recipe_references_are_valid(self):
        self.assertEqual(
            set(self.ingredients_by_id), {item["id"] for item in self.ingredients_doc["ingredients"]}
        )
        self.assertEqual(
            len(self.ingredients_by_id), len(self.ingredients_doc["ingredients"])
        )
        self.assertEqual(
            set(self.recipes_by_id), {item["id"] for item in self.recipes_doc["recipes"]}
        )
        self.assertEqual(len(self.recipes_by_id), len(self.recipes_doc["recipes"]))
        for recipe in self.recipes_doc["recipes"]:
            self.assertTrue(recipe["instructions"].strip())
            self.assertGreater(recipe["base_servings"], 0)
            self.assertTrue(recipe["ingredients"])
            self.assertGreater(recipe["base_servings"], 0)
            ids = [item["ingredient_id"] for item in recipe["ingredients"]]
            self.assertEqual(len(ids), len(set(ids)))
            for item in recipe["ingredients"]:
                ingredient = self.ingredients_by_id[item["ingredient_id"]]
                self.assertEqual(item["unit"], ingredient["canonical_unit"])
                self.assertNotIn("0.333333", item["quantity"])
                self.assertNotIn("0.666667", item["quantity"])

    def test_menu_block_coverage(self):
        block_counts = Counter()
        for menu in self.inventory["menus"]:
            for section, blocks in menu["sections"].items():
                for block in blocks:
                    block_counts[block["type"]] += 1
                    if block["type"] == "dish":
                        did = block["dish_entity_id"]
                        title = self.occurrences[block["title_occurrence_id"]]["label"]
                        items_sig = block_item_signature(
                            self.occurrences,
                            block["occurrence_ids"],
                            block["title_occurrence_id"],
                        )
                        entry = self.documentary_by_entity[did]
                        variants = entry.get("recipe_variants", [])
                        matches = [
                            variant
                            for variant in variants
                            if variant["source_title"] == title
                            and tuple(
                                sorted(
                                    (
                                        item["entity_id"],
                                        quantity_signature_from_documentary_item(item),
                                    )
                                    for item in variant["items"]
                                )
                            )
                            == items_sig
                        ]
                        self.assertTrue(
                            matches,
                            msg=f"Dish block not covered: menu {menu['number']} {section} {title}",
                        )
                        variant = matches[0]
                        self.assertTrue(
                            any(
                                ref["occurrence_ids"] == block["occurrence_ids"]
                                for ref in variant["blocks"]
                            ),
                            msg=f"Block occurrence refs not preserved for {title}",
                        )
                        if variant["status"] in ("operational", "approved"):
                            self.assertIn(variant["app_recipe_id"], self.recipes_by_id)
                            if variant["status"] == "operational":
                                expected = [
                                    {
                                        "ingredient_id": item["app_ingredient_id"],
                                        "quantity": builder.convert_quantity(
                                            {
                                                "kind": "exact",
                                                "amount_fraction": item["amount_fraction"],
                                                "unit": item["unit"],
                                            }
                                        )[1]["amount"],
                                        "unit": builder.convert_quantity(
                                            {
                                                "kind": "exact",
                                                "amount_fraction": item["amount_fraction"],
                                                "unit": item["unit"],
                                            }
                                        )[1]["unit"],
                                    }
                                    for item in variant["items"]
                                ]
                                self.assertEqual(
                                    self.recipes_by_id[variant["app_recipe_id"]]["ingredients"],
                                    expected,
                                )
                        else:
                            self.assertTrue(variant["pending"])
                            self.assertTrue(
                                any(
                                    reason.split(":", 1)[0]
                                    in (
                                        "to_taste",
                                        "non_representable_fraction",
                                        "incompatible_unit",
                                        "unit_mismatch",
                                        "missing_quantity",
                                    )
                                    for reason in variant["pending"]
                                )
                            )
                    elif block["type"] == "preparation":
                        did = block["dish_entity_id"]
                        entry = self.documentary_by_entity[did]
                        variants = entry.get("recipe_variants", [])
                        self.assertEqual(len(variants), 1)
                        self.assertEqual(variants[0]["status"], "pending")
                        self.assertTrue(
                            any(
                                "preparation_block_pending" in reason
                                for reason in variants[0]["pending"]
                            )
                        )
                        self.assertEqual(
                            variants[0]["blocks"][0]["occurrence_ids"],
                            block["occurrence_ids"],
                        )
                    elif block["type"] == "component_group":
                        for occ_id in block["occurrence_ids"]:
                            occurrence = self.occurrences[occ_id]
                            entity_id = occurrence.get("entity_id")
                            if entity_id is None:
                                self.assertEqual(occurrence["record_type"], "menu_marker")
                                continue
                            entry = self.documentary_by_entity[entity_id]
                            q = occurrence.get("quantity")
                            record_sig = quantity_signature_from_inventory(q)
                            found = False
                            for quantity in entry["quantities"]:
                                doc_sig = quantity_signature_from_documentary_item(
                                    quantity
                                )
                                if (
                                    doc_sig == record_sig
                                    and occurrence["page_physical"]
                                    in quantity["pages_physical"]
                                ):
                                    found = True
                                    break
                            self.assertTrue(
                                found,
                                msg=(
                                    f"Component-group occurrence not documented: "
                                    f"{occ_id} {entity_id}"
                                ),
                            )
        self.assertEqual(
            block_counts,
            Counter({"component_group": 111, "dish": 101, "preparation": 1}),
        )

    def test_exact_conversions_and_explicit_pending_separation(self):
        self.assertEqual(
            builder.convert_quantity(
                {"kind": "exact", "amount_fraction": "1/2", "unit": "taza"}
            )[1],
            {"family": "ml", "unit": "ml", "amount": "120"},
        )
        self.assertEqual(
            builder.convert_quantity(
                {"kind": "exact", "amount_fraction": "1/3", "unit": "taza"}
            )[1],
            {"family": "ml", "unit": "ml", "amount": "80"},
        )
        self.assertEqual(
            builder.convert_quantity(
                {"kind": "exact", "amount_fraction": "2", "unit": "cucharada"}
            )[1],
            {"family": "ml", "unit": "ml", "amount": "30"},
        )
        self.assertEqual(
            builder.convert_quantity(
                {"kind": "exact", "amount_fraction": "1 1/2", "unit": "cucharadita"}
            )[1],
            {"family": "ml", "unit": "ml", "amount": "7.5"},
        )
        self.assertEqual(
            builder.convert_quantity(
                {"kind": "exact", "amount_fraction": "1/2", "unit": "pieza"}
            )[1],
            {"family": "piece", "unit": "piece", "amount": "0.5"},
        )
        ok, payload = builder.convert_quantity(
            {"kind": "exact", "amount_fraction": "1/3", "unit": "pieza"}
        )
        self.assertFalse(ok)
        self.assertEqual(payload["code"], "non_representable_fraction")
        ok, payload = builder.convert_quantity(
            {"kind": "exact", "amount_fraction": "2", "unit": "rebanada"}
        )
        self.assertFalse(ok)
        self.assertEqual(payload["code"], "incompatible_unit")
        ok, payload = builder.convert_quantity(
            {"kind": "to_taste", "raw": "al gusto"}
        )
        self.assertFalse(ok)
        self.assertEqual(payload["code"], "to_taste")
        ok, payload = builder.convert_quantity(None)
        self.assertFalse(ok)
        self.assertEqual(payload["code"], "missing_quantity")

        all_documentary = json.dumps(
            self.documentary_doc, ensure_ascii=False
        )
        self.assertIn("1/3 pieza", all_documentary)
        self.assertIn("non_representable_fraction", all_documentary)
        self.assertIn("incompatible_unit", all_documentary)
        self.assertNotIn("0.333333", all_documentary)
        self.assertNotIn("0.666667", all_documentary)
        self.assertNotIn("0.333333", json.dumps(self.recipes_doc))
        self.assertNotIn("0.666667", json.dumps(self.recipes_doc))
        # Volume is never converted to mass: every ingredient item has the
        # same family (ml/g/piece) as its canonical unit.
        for recipe in self.recipes_doc["recipes"]:
            for item in recipe["ingredients"]:
                ingredient = self.ingredients_by_id[item["ingredient_id"]]
                self.assertEqual(item["unit"], ingredient["canonical_unit"])
        # Unquantified ingredients are not omitted from the documentary record.
        aguacate = self.documentary_by_entity["ing:aguacate"]
        self.assertIn("piece", {item["canonical_unit"] for item in self.ingredients_doc["ingredients"] if item["id"] == "ing_aguacate"})
        self.assertTrue(
            any(q["kind"] == "exact" and q["amount_fraction"] == "1/3" for q in aguacate["quantities"])
        )
        cebolla = self.documentary_by_entity["ing:cebolla"]
        self.assertTrue(
            any(q["kind"] == "to_taste" for q in cebolla["quantities"])
        )
        self.assertFalse(cebolla["app_ids"])
        self.assertTrue(cebolla["pending"])

    def test_examples_variants_and_ambiguities_preserved(self):
        self.assertEqual(len(self.documentary_doc["examples"]), 8)
        expected_example_ids = [e["id"] for e in self.inventory["examples"]]
        self.assertEqual(
            [e["id"] for e in self.documentary_doc["examples"]],
            expected_example_ids,
        )
        for inventory_example, example in zip(
            self.inventory["examples"], self.documentary_doc["examples"]
        ):
            self.assertEqual(example["page_physical"], inventory_example["page_physical"])
            self.assertEqual(example["page_printed"], inventory_example["page_printed"])
            self.assertEqual(
                [item["occurrence_id"] for item in example["items"]],
                [item["occurrence_id"] for item in inventory_example["items"]],
            )
            for inv_item, doc_item in zip(
                inventory_example["items"], example["items"]
            ):
                self.assertEqual(doc_item["entity_id"], inv_item["entity_id"])
                self.assertEqual(
                    quantity_signature_from_documentary_item(doc_item),
                    quantity_signature_from_inventory(inv_item.get("quantity")),
                )
        self.assertEqual(len(self.documentary_doc["ambiguities"]), 25)
        self.assertEqual(
            [item["id"] for item in self.documentary_doc["ambiguities"]],
            [item["id"] for item in self.inventory["ambiguities"]],
        )
        # Distinct grouped dish variants are retained in documentary records,
        # and each variant is either an operational recipe or explicitly pending.
        for entity_id, entity in self.entities.items():
            if entity["kind"] != "dish":
                continue
            entry = self.documentary_by_entity[entity_id]
            self.assertEqual(entry["source_labels"], entity["source_labels"])
            for variant in entry.get("recipe_variants", []):
                self.assertTrue(
                    variant["status"] in ("approved", "operational", "pending")
                )
                if variant["status"] == "pending":
                    self.assertTrue(variant["pending"])
        grouped = self.documentary_by_entity["dish:chayote_con_queso"]
        self.assertEqual(
            {
                variant["source_title"]
                for variant in grouped["recipe_variants"]
            },
            {"Chayote con queso", "Chayotes al horno con queso"},
        )
        # Approved entity with a genuinely different documented menu variant
        # keeps the approved recipe untouched and adds a separate pending recipe.
        huevo = self.documentary_by_entity["dish:huevo_a_la_mexicana"]
        self.assertIn("mexican_eggs", huevo["app_ids"])
        self.assertIn("dish_huevo_a_la_mexicana", huevo["app_ids"])
        approved = next(r for r in self.recipes_doc["recipes"] if r["id"] == "mexican_eggs")
        self.assertEqual(approved, builder.APPROVED_RECIPES[1])

    def test_reproducible_output(self):
        with tempfile.TemporaryDirectory() as first, tempfile.TemporaryDirectory() as second:
            files_a = builder.build_to_directory(HERE / "cartera_inventory.json", Path(first))
            files_b = builder.build_to_directory(HERE / "cartera_inventory.json", Path(second))
            for name in files_a:
                self.assertEqual(
                    files_a[name].read_bytes(), files_b[name].read_bytes(), msg=name
                )
            # Deterministic check CLI reports no stale files for a fresh build.
            self.assertEqual(
                builder.check_committed(HERE / "cartera_inventory.json", Path(first)),
                [],
            )

    def test_committed_assets_match_deterministic_build(self):
        self.assertEqual(
            builder.check_committed(
                HERE / "cartera_inventory.json", builder.DEFAULT_OUTPUT_DIR
            ),
            [],
        )


if __name__ == "__main__":
    unittest.main()
