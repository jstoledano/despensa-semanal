#!/usr/bin/env python3
"""Build the app catalog (v2) from the validated cartera inventory.

Usage:
    python3 tool/catalog/build_app_catalog.py
    python3 tool/catalog/build_app_catalog.py --check
    python3 tool/catalog/build_app_catalog.py --output-dir /tmp/catalog
"""

from __future__ import annotations

import argparse
import copy
import itertools
import json
import re
import sys
from collections import Counter, defaultdict
from fractions import Fraction
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
DEFAULT_INVENTORY = HERE / "cartera_inventory.json"
DEFAULT_OUTPUT_DIR = REPO_ROOT / "assets" / "data"

sys.path.insert(0, str(HERE))
import validate_cartera as validator  # noqa: E402

SCHEMA_VERSION = 1
CATALOG_VERSION = 2

VOLUME_FACTORS_ML = {
    "taza": 240,
    "cucharada": 15,
    "cucharadita": 5,
}
MASS_UNITS = {"g"}
VOLUME_UNITS = {"ml", "taza", "cucharada", "cucharadita"}
PIECE_UNITS = {"pieza"}
INCOMPATIBLE_UNITS = {"rebanada", "lata", "porcion", "vaso"}
FAMILY_PRIORITY = ("g", "ml", "piece")

# Exact, owner-approved sample. These entries must remain byte-for-byte equal
# in value after generation; only catalog_version changes at the document top.
APPROVED_INGREDIENTS = [
    {
        "id": "chicken",
        "name": "Pollo",
        "category": "poultry",
        "canonical_unit": "g",
    },
    {
        "id": "corn_tortilla",
        "name": "Tortilla de maíz",
        "category": "cereal",
        "canonical_unit": "piece",
    },
    {
        "id": "egg",
        "name": "Huevo",
        "category": "egg",
        "canonical_unit": "piece",
    },
    {
        "id": "egg_whites",
        "name": "Claras de huevo",
        "category": "egg",
        "canonical_unit": "piece",
    },
    {
        "id": "lettuce",
        "name": "Lechuga",
        "category": "vegetable",
        "canonical_unit": "ml",
    },
    {
        "id": "mushrooms",
        "name": "Champiñones",
        "category": "vegetable",
        "canonical_unit": "ml",
    },
    {
        "id": "oil",
        "name": "Aceite",
        "category": "fat",
        "canonical_unit": "ml",
    },
    {
        "id": "olive_oil",
        "name": "Aceite de oliva",
        "category": "fat",
        "canonical_unit": "ml",
    },
    {
        "id": "panela_cheese",
        "name": "Queso panela",
        "category": "dairy",
        "canonical_unit": "g",
    },
    {
        "id": "purslane",
        "name": "Verdolagas",
        "category": "vegetable",
        "canonical_unit": "ml",
    },
    {
        "id": "red_rice",
        "name": "Arroz rojo",
        "category": "cereal",
        "canonical_unit": "ml",
    },
    {
        "id": "tomato",
        "name": "Jitomate",
        "category": "vegetable",
        "canonical_unit": "piece",
    },
    {
        "id": "tuna",
        "name": "Atún",
        "category": "seafood",
        "canonical_unit": "g",
    },
    {
        "id": "zucchini_blossom",
        "name": "Flor de calabaza",
        "category": "vegetable",
        "canonical_unit": "ml",
    },
]

APPROVED_RECIPES = [
    {
        "id": "chicken_with_purslane",
        "name": "Pollo con verdolagas",
        "instructions": "Cocinar el pollo con las verdolagas y el aceite. Servir con el arroz rojo y las tortillas de maíz.",
        "base_servings": 1,
        "ingredients": [
            {"ingredient_id": "chicken", "quantity": "60", "unit": "g"},
            {"ingredient_id": "purslane", "quantity": "240", "unit": "ml"},
            {"ingredient_id": "red_rice", "quantity": "60", "unit": "ml"},
            {"ingredient_id": "oil", "quantity": "5", "unit": "ml"},
            {"ingredient_id": "corn_tortilla", "quantity": "2", "unit": "piece"},
        ],
        "source": "cartera_alimentacion_2024:printed_page_18:pdf_page_19:md_lines_594-603:day_8_lunch:pollo_con_verdolagas",
    },
    {
        "id": "mexican_eggs",
        "name": "Huevos a la mexicana",
        "instructions": "Picar el jitomate y cocinarlo en el aceite. Agregar los huevos y mezclar hasta que cuajen.",
        "base_servings": 1,
        "ingredients": [
            {"ingredient_id": "egg", "quantity": "2", "unit": "piece"},
            {"ingredient_id": "tomato", "quantity": "1", "unit": "piece"},
            {"ingredient_id": "oil", "quantity": "5", "unit": "ml"},
        ],
        "source": "cartera_alimentacion_2024:printed_page_12:pdf_page_13:md_lines_374-376:huevos_a_la_mexicana",
    },
    {
        "id": "mushroom_omelette",
        "name": "Omelette de champiñones",
        "instructions": "Cocinar los champiñones en el aceite; agregar las claras de huevo y cocinar hasta que cuajen. Servir con las tortillas de maíz.",
        "base_servings": 1,
        "ingredients": [
            {"ingredient_id": "egg_whites", "quantity": "4", "unit": "piece"},
            {"ingredient_id": "mushrooms", "quantity": "120", "unit": "ml"},
            {"ingredient_id": "corn_tortilla", "quantity": "2", "unit": "piece"},
            {"ingredient_id": "oil", "quantity": "5", "unit": "ml"},
        ],
        "source": "cartera_alimentacion_2024:printed_page_25:pdf_page_26:md_lines_890-895:day_22_breakfast:omelette_de_champinones",
    },
    {
        "id": "tuna_salad",
        "name": "Ensalada de atún",
        "instructions": "Rebanar la lechuga y mezclarla con el atún listo para consumir y el aceite de oliva.",
        "base_servings": 1,
        "ingredients": [
            {"ingredient_id": "tuna", "quantity": "30", "unit": "g"},
            {"ingredient_id": "lettuce", "quantity": "720", "unit": "ml"},
            {"ingredient_id": "olive_oil", "quantity": "5", "unit": "ml"},
        ],
        "source": "cartera_alimentacion_2024:printed_page_13:pdf_page_14:md_lines_406-408:ensalada_de_atun",
    },
    {
        "id": "zucchini_blossom_quesadillas",
        "name": "Quesadillas con flor de calabaza",
        "instructions": "Cocinar la flor de calabaza en el aceite. Rellenar las tortillas con la flor y el queso panela y calentar hasta que el relleno esté caliente.",
        "base_servings": 1,
        "ingredients": [
            {"ingredient_id": "zucchini_blossom", "quantity": "240", "unit": "ml"},
            {"ingredient_id": "panela_cheese", "quantity": "80", "unit": "g"},
            {"ingredient_id": "corn_tortilla", "quantity": "2", "unit": "piece"},
            {"ingredient_id": "oil", "quantity": "5", "unit": "ml"},
        ],
        "source": "cartera_alimentacion_2024:printed_page_16:pdf_page_17:md_lines_485-490:day_3_breakfast:quesadillas_con_flor_de_calabaza",
    },
]

APPROVED_ENTITY_TO_INGREDIENT = {
    "ing:pollo": "chicken",
    "ing:tortilla_de_maiz": "corn_tortilla",
    "ing:huevo": "egg",
    "ing:clara_de_huevo": "egg_whites",
    "ing:lechuga": "lettuce",
    "ing:champinon": "mushrooms",
    "ing:aceite": "oil",
    "ing:aceite_de_oliva": "olive_oil",
    "ing:queso_panela": "panela_cheese",
    "ing:verdolaga": "purslane",
    "prep:arroz_rojo": "red_rice",
    "ing:jitomate": "tomato",
    "ing:atun": "tuna",
    "ing:flor_de_calabaza": "zucchini_blossom",
}

APPROVED_DISH_TO_RECIPE = {
    "dish:huevo_a_la_mexicana": "mexican_eggs",
    "dish:ensalada_de_atun": "tuna_salad",
    "dish:quesadillas_con_flor_de_calabaza": "zucchini_blossom_quesadillas",
    "dish:pollo_con_verdolagas": "chicken_with_purslane",
    "dish:omelette_de_champinones": "mushroom_omelette",
}

APPROVED_INGREDIENT_IDS = {item["id"] for item in APPROVED_INGREDIENTS}
APPROVED_RECIPE_IDS = {item["id"] for item in APPROVED_RECIPES}
APPROVED_INGREDIENT_UNITS = {
    item["id"]: item["canonical_unit"] for item in APPROVED_INGREDIENTS
}
APPROVED_RECIPE_INGREDIENTS = {
    recipe["id"]: {
        (ingredient["ingredient_id"], ingredient["quantity"], ingredient["unit"])
        for ingredient in recipe["ingredients"]
    }
    for recipe in APPROVED_RECIPES
}

STATE_ID_RE = re.compile(r"^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$")


class CatalogBuildError(RuntimeError):
    pass


def entity_slug(entity_id: str) -> str:
    if ":" not in entity_id:
        raise CatalogBuildError(f"Unexpected entity id without kind prefix: {entity_id}")
    return entity_id.split(":", 1)[1]


def entity_key_prefix(entity_id: str) -> str:
    kind = entity_id.split(":", 1)[0]
    if kind == "ing":
        return "ing"
    if kind == "prep":
        return "prep"
    if kind == "bev":
        return "bev"
    if kind == "dish":
        return "dish"
    raise CatalogBuildError(f"Unknown entity kind prefix: {entity_id}")


def app_ingredient_id(entity_id: str, entity_kind: str) -> str:
    if entity_id in APPROVED_ENTITY_TO_INGREDIENT:
        return APPROVED_ENTITY_TO_INGREDIENT[entity_id]
    prefix = {"ingredient": "ing", "preparation": "prep", "beverage": "bev"}[
        entity_kind
    ]
    candidate = f"{prefix}_{entity_slug(entity_id)}"
    validate_app_id(candidate)
    return candidate


def app_recipe_id(dish_entity_id: str, ordinal: int) -> str:
    base = f"dish_{entity_slug(dish_entity_id)}"
    candidate = base if ordinal == 1 else f"{base}_v{ordinal}"
    validate_app_id(candidate)
    return candidate


def validate_app_id(value: str) -> None:
    if len(value) > 100 or not STATE_ID_RE.match(value):
        raise CatalogBuildError(f"Invalid app id generated: {value}")


def parse_fraction(text: str) -> Fraction:
    if not isinstance(text, str) or not text.strip():
        raise ValueError(f"empty fraction: {text!r}")
    parts = text.strip().split()
    if len(parts) == 1:
        return Fraction(parts[0])
    if len(parts) == 2:
        return Fraction(int(parts[0])) + Fraction(parts[1])
    raise ValueError(f"unsupported mixed fraction: {text!r}")


def fraction_to_decimal_string(value: Fraction) -> str | None:
    """Return an exact normalized decimal string, or None if non-terminating."""
    if value <= 0:
        raise ValueError("quantity must be positive")
    numerator = value.numerator
    denominator = value.denominator
    twos = 0
    fives = 0
    reduced = denominator
    while reduced % 2 == 0:
        twos += 1
        reduced //= 2
    while reduced % 5 == 0:
        fives += 1
        reduced //= 5
    if reduced != 1:
        return None
    scale = max(twos, fives)
    scaled = numerator * (10**scale)
    if scaled % denominator != 0:
        raise CatalogBuildError("non-exact decimal scaling")
    unscaled = scaled // denominator
    if scale == 0:
        return str(unscaled)
    digits = str(unscaled).rjust(scale + 1, "0")
    integer_part = digits[:-scale]
    fraction_part = digits[-scale:].rstrip("0")
    return f"{integer_part}.{fraction_part}" if fraction_part else integer_part


def quantity_family(quantity: dict | None) -> str | None:
    """Convertible canonical family documented by an exact quantity, if any."""
    if not isinstance(quantity, dict) or quantity.get("kind") != "exact":
        return None
    unit = quantity.get("unit")
    if unit in MASS_UNITS:
        return "g"
    if unit in VOLUME_UNITS:
        return "ml"
    if unit in PIECE_UNITS:
        return "piece"
    return None


def convert_quantity(quantity: dict | None):
    """Convert one documented quantity without rounding.

    Returns a tuple (ok, payload). On success payload is
    {"family", "unit", "amount"}. On failure payload is
    {"code", "detail"}.
    """
    if quantity is None:
        return False, {"code": "missing_quantity", "detail": "sin cantidad"}
    if not isinstance(quantity, dict):
        return False, {"code": "invalid_quantity", "detail": "cantidad inválida"}
    kind = quantity.get("kind")
    if kind == "to_taste":
        return False, {
            "code": "to_taste",
            "detail": "documentado como «al gusto» sin cantidad numérica",
        }
    if kind != "exact":
        return False, {
            "code": "unknown_quantity_kind",
            "detail": f"tipo de cantidad desconocido: {kind!r}",
        }
    unit = quantity.get("unit")
    if unit in INCOMPATIBLE_UNITS:
        return False, {
            "code": "incompatible_unit",
            "detail": f"unidad «{unit}» sin factor validado a g/ml/piece",
        }
    if unit in MASS_UNITS:
        family = "g"
        factor = Fraction(1)
    elif unit in VOLUME_UNITS:
        family = "ml"
        factor = Fraction(VOLUME_FACTORS_ML.get(unit, 1))
    elif unit in PIECE_UNITS:
        family = "piece"
        factor = Fraction(1)
    else:
        return False, {
            "code": "unknown_unit",
            "detail": f"unidad desconocida: {unit!r}",
        }
    fraction_text = quantity.get("amount_fraction")
    try:
        amount = parse_fraction(fraction_text)
    except (ValueError, ZeroDivisionError):
        return False, {
            "code": "invalid_fraction",
            "detail": f"fracción inválida: {fraction_text!r}",
        }
    converted = amount * factor
    if converted <= 0:
        return False, {"code": "non_positive_quantity", "detail": "cantidad no positiva"}
    decimal_string = fraction_to_decimal_string(converted)
    if decimal_string is None:
        return False, {
            "code": "non_representable_fraction",
            "detail": (
                f"fracción no representable exactamente: "
                f"{fraction_text} {unit}; no se redondea"
            ),
        }
    return True, {
        "family": family,
        "unit": family,
        "amount": decimal_string,
    }


def original_quantity_record(quantity: dict | None) -> dict:
    if quantity is None:
        return {"kind": "missing"}
    kind = quantity.get("kind")
    if kind == "to_taste":
        return {"kind": "to_taste", "raw": quantity.get("raw")}
    if kind == "exact":
        return {
            "kind": "exact",
            "raw": quantity.get("raw"),
            "amount_fraction": quantity.get("amount_fraction"),
            "unit": quantity.get("unit"),
        }
    return {"kind": kind, "raw": quantity.get("raw")}


def original_quantity_signature(quantity: dict | None) -> tuple:
    if quantity is None:
        return ("missing",)
    kind = quantity.get("kind")
    if kind == "exact":
        return ("exact", quantity.get("amount_fraction"), quantity.get("unit"))
    if kind == "to_taste":
        return ("to_taste",)
    return (kind,)


def sort_pages(pages) -> list[int]:
    return sorted({int(page) for page in pages})


def pages_printed_for(pages: list[int]) -> list[int]:
    return [page - 1 if 2 <= page <= 45 else page for page in pages]


def join_spanish(items: list[str]) -> str:
    if not items:
        return ""
    if len(items) == 1:
        return items[0]
    return ", ".join(items[:-1]) + " y " + items[-1]


class CatalogBuilder:
    def __init__(self, inventory: dict):
        self.inventory = inventory
        self.entities: dict = inventory["entities"]
        self.occurrences: dict = {
            occ["id"]: occ for occ in inventory["occurrences"]
        }
        self.ambiguities_by_entity: dict[str, list[str]] = defaultdict(list)
        for ambiguity in inventory["ambiguities"]:
            for entity in self.entities.values():
                if ambiguity["id"] in entity.get("ambiguity_ids", []):
                    self.ambiguities_by_entity[entity["id"]].append(ambiguity["id"])
        self.family_counts: dict[str, Counter] = {}
        self.canonical_units: dict[str, str] = {}
        self.mixed_unit_pending: dict[str, str] = {}
        self.app_ingredients: list[dict] = [copy.deepcopy(i) for i in APPROVED_INGREDIENTS]
        self.app_ingredient_by_entity: dict[str, str] = {}
        self.ingredient_entities_by_id: dict[str, dict] = {}
        self.ingredient_by_id: dict[str, dict] = {}
        self.new_ingredient_pending: dict[str, list[str]] = defaultdict(list)
        self.recipe_variants_by_entity: dict[str, list[dict]] = {}
        self.new_recipes: list[dict] = []
        self.new_recipe_pending: dict[str, list[str]] = {}
        self.dish_variant_links: dict[str, list[dict]] = {}
        self.example_links: dict[str, str | None] = {}
        self._check_fixed_mappings()
        self._compute_canonical_units()
        self._build_ingredients()
        self._build_recipe_variants()
        self._build_recipes()
        self._build_documentary_entities()
        self._build_documentary_examples()

    def _check_fixed_mappings(self) -> None:
        for entity_id, ingredient_id in APPROVED_ENTITY_TO_INGREDIENT.items():
            if entity_id not in self.entities:
                raise CatalogBuildError(f"Missing approved entity: {entity_id}")
        for dish_entity, recipe_id in APPROVED_DISH_TO_RECIPE.items():
            if dish_entity not in self.entities:
                raise CatalogBuildError(f"Missing approved dish entity: {dish_entity}")
            if recipe_id not in APPROVED_RECIPE_IDS:
                raise CatalogBuildError(f"Missing approved recipe: {recipe_id}")
        for ingredient in APPROVED_INGREDIENTS:
            entity_id = next(
                key
                for key, value in APPROVED_ENTITY_TO_INGREDIENT.items()
                if value == ingredient["id"]
            )
            if self.entities[entity_id]["kind"] not in ("ingredient", "preparation"):
                raise CatalogBuildError(
                    f"Approved ingredient mapped to invalid entity kind: {entity_id}"
                )

    def _documented_family_counts(self, entity_id: str) -> Counter:
        if entity_id in self.family_counts:
            return self.family_counts[entity_id]
        counts: Counter = Counter()
        entity = self.entities[entity_id]
        for ref in entity.get("occ_refs", []):
            occurrence = self.occurrences[ref]
            family = quantity_family(occurrence.get("quantity"))
            if family:
                counts[family] += 1
        self.family_counts[entity_id] = counts
        return counts

    def _candidate_units(self, entity_id: str) -> list[str]:
        counts = self._documented_family_counts(entity_id)
        return sorted(counts, key=lambda unit: (-counts[unit], unit))

    def _compute_canonical_units(self) -> None:
        mixed_entities: list[str] = []
        for entity_id, entity in sorted(self.entities.items()):
            if entity["kind"] not in ("ingredient", "preparation", "beverage"):
                continue
            if entity_id in APPROVED_ENTITY_TO_INGREDIENT:
                self.canonical_units[entity_id] = APPROVED_INGREDIENT_UNITS[
                    APPROVED_ENTITY_TO_INGREDIENT[entity_id]
                ]
                if entity["kind"] in ("ingredient", "preparation"):
                    self.app_ingredient_by_entity[entity_id] = app_ingredient_id(
                        entity_id, entity["kind"]
                    )
                continue
            candidates = self._candidate_units(entity_id)
            if not candidates:
                continue
            if entity["kind"] in ("ingredient", "preparation"):
                self.app_ingredient_by_entity[entity_id] = app_ingredient_id(
                    entity_id, entity["kind"]
                )
            if len(candidates) == 1:
                self.canonical_units[entity_id] = candidates[0]
            else:
                mixed_entities.append(entity_id)
        if not mixed_entities:
            return
        choices = [self._candidate_units(entity_id) for entity_id in mixed_entities]
        best_assignment = None
        best_score = None
        for combination in itertools.product(*choices):
            assignment = dict(zip(mixed_entities, combination))
            trial_units = {**self.canonical_units, **assignment}
            complete_count = 0
            matched_occurrences = 0
            for variant in self._collect_dish_variant_candidates():
                ok, _items, _pending = self._evaluate_variant(
                    variant, trial_units, apply_approved=False
                )
                if ok:
                    complete_count += 1
            for occurrence in self.occurrences.values():
                if occurrence.get("record_type") not in (
                    "menu_item",
                    "menu_preparation",
                    "example_item",
                ):
                    continue
                entity_id = occurrence.get("entity_id")
                if entity_id not in trial_units:
                    continue
                family = quantity_family(occurrence.get("quantity"))
                if family and trial_units[entity_id] == family:
                    matched_occurrences += 1
            score = (complete_count, matched_occurrences)
            if best_score is None or score > best_score:
                best_score = score
                best_assignment = assignment
        self.canonical_units.update(best_assignment)
        # Record the mixed-unit note for documentary.
        self.mixed_unit_pending = {
            entity_id: (
                "mixed_units: unidades mixtas documentadas; se elige «"
                + assignment
                + "» como unidad canónica y no se convierten otras unidades sin factor validado"
            )
            for entity_id, assignment in best_assignment.items()
        }

    def _ingredient_record_for_entity(self, entity_id: str, unit: str) -> dict:
        entity = self.entities[entity_id]
        app_id = app_ingredient_id(entity_id, entity["kind"])
        aliases = []
        for alias in list(entity.get("aliases", [])) + list(entity.get("source_labels", [])):
            if isinstance(alias, str) and alias.strip() and alias != entity["canonical_name"]:
                aliases.append(alias)
        aliases = sorted(set(aliases))
        tags = sorted(
            {
                tag
                for tag in entity.get("tags", [])
                if isinstance(tag, str) and tag.strip()
            }
            | {"culinary_review_pending"}
        )
        record = {
            "id": app_id,
            "name": entity["canonical_name"],
            "category": entity.get("category") or "other",
            "canonical_unit": unit,
        }
        if aliases:
            record["aliases"] = aliases
        if tags:
            record["tags"] = tags
        return record

    def _build_ingredients(self) -> None:
        new_records: list[tuple[str, dict]] = []
        for entity_id in sorted(self.entities):
            entity = self.entities[entity_id]
            if entity["kind"] not in ("ingredient", "preparation"):
                continue
            if entity_id in APPROVED_ENTITY_TO_INGREDIENT:
                app_id = APPROVED_ENTITY_TO_INGREDIENT[entity_id]
                self.app_ingredient_by_entity[entity_id] = app_id
                self.ingredient_entities_by_id[app_id] = entity
                continue
            unit = self.canonical_units.get(entity_id)
            if unit is None:
                continue
            record = self._ingredient_record_for_entity(entity_id, unit)
            new_records.append((entity_id, record))
            self.app_ingredient_by_entity[entity_id] = record["id"]
            self.ingredient_entities_by_id[record["id"]] = entity
            self._collect_entity_direct_pending(entity_id, unit, self.new_ingredient_pending[entity_id])
        new_records.sort(key=lambda pair: pair[1]["id"])
        for entity_id, record in new_records:
            self.app_ingredients.append(record)
        if len({item["id"] for item in self.app_ingredients}) != len(self.app_ingredients):
            raise CatalogBuildError("Duplicate app ingredient id generated")
        for item in self.app_ingredients:
            self.ingredient_by_id[item["id"]] = item
        for ingredient in APPROVED_INGREDIENTS:
            if ingredient["id"] not in self.ingredient_by_id:
                raise CatalogBuildError(f"Missing approved ingredient: {ingredient['id']}")
        for entity_id, app_id in self.app_ingredient_by_entity.items():
            if self.ingredient_by_id[app_id]["canonical_unit"] != self.canonical_units[entity_id]:
                raise CatalogBuildError(f"Canonical unit mismatch for {entity_id}")

    def _collect_entity_direct_pending(
        self, entity_id: str, canonical_unit: str | None, target: list[str]
    ) -> None:
        entity = self.entities[entity_id]
        quantities = []
        for ref in entity.get("occ_refs", []):
            occurrence = self.occurrences[ref]
            q = occurrence.get("quantity")
            quantities.append((occurrence, q))
        if not quantities:
            if entity.get("component_occ_refs"):
                target.append(
                    "component_only: solo documentado como componente de "
                    "preparaciones/mezclas; sin cantidad propia (cantidad "
                    "compartida o al gusto)"
                )
            else:
                target.append("missing_quantity: sin ocurrencias con cantidad documentada")
            return
        issue_keys: set[str] = set()
        for occurrence, q in quantities:
            ok, payload = convert_quantity(q)
            if not ok:
                code = payload["code"]
                detail = payload["detail"]
                if code == "incompatible_unit":
                    issue_keys.add(f"incompatible_unit: ocurrencia con {detail}")
                elif code == "non_representable_fraction":
                    issue_keys.add(f"non_representable_fraction: ocurrencia con {detail}")
                elif code == "to_taste":
                    issue_keys.add("to_taste: cantidad «al gusto» sin cantidad numérica en ocurrencia")
                elif code == "missing_quantity":
                    issue_keys.add("missing_quantity: ocurrencia sin cantidad documentada")
                else:
                    issue_keys.add(f"{code}: {detail}")
                continue
            if canonical_unit is not None and payload["family"] != canonical_unit:
                issue_keys.add(
                    f"unit_mismatch: {payload['family']} ≠ {canonical_unit} "
                    f"({q.get('raw') if isinstance(q, dict) else ''})"
                )
        if entity_id in getattr(self, "mixed_unit_pending", {}):
            issue_keys.add(self.mixed_unit_pending[entity_id])
        target.extend(sorted(issue_keys))

    def _collect_dish_variant_candidates(self) -> list[dict]:
        if hasattr(self, "_variant_candidates_cache"):
            return self._variant_candidates_cache
        candidates: dict[tuple, dict] = {}
        # Menu dish blocks, in deterministic menu/section order.
        for menu in self.inventory["menus"]:
            for section, blocks in menu["sections"].items():
                for block in blocks:
                    if block["type"] != "dish":
                        continue
                    dish_entity_id = block.get("dish_entity_id")
                    if not dish_entity_id:
                        continue
                    title_occ = self.occurrences[block["title_occurrence_id"]]
                    items = [
                        self.occurrences[occ_id]
                        for occ_id in block["occurrence_ids"]
                        if self.occurrences[occ_id]["record_type"]
                        in ("menu_item", "menu_preparation")
                        and occ_id != block["title_occurrence_id"]
                    ]
                    signature = (
                        title_occ["label"],
                        tuple(
                            sorted(
                                (
                                    item["entity_id"],
                                    original_quantity_signature(item.get("quantity")),
                                )
                                for item in items
                            )
                        ),
                    )
                    block_ref = {
                        "menu_number": menu["number"],
                        "meal_slot": section,
                        "page_physical": menu["page_physical"],
                        "page_printed": menu["page_printed"],
                        "title_occurrence_id": block["title_occurrence_id"],
                        "occurrence_ids": list(block["occurrence_ids"]),
                    }
                    if signature in candidates:
                        candidates[signature]["blocks"].append(block_ref)
                        continue
                    candidates[signature] = {
                        "dish_entity_id": dish_entity_id,
                        "title": title_occ["label"],
                        "title_occurrence": title_occ,
                        "items": items,
                        "blocks": [block_ref],
                        "example": None,
                        "order": (menu["number"], block["block_index"], title_occ["id"]),
                    }
        # Example dishes linked to a dish entity.
        for example in self.inventory["examples"]:
            dish_entity_id = example.get("dish_entity_id")
            if not dish_entity_id:
                continue
            dish_occ = self.occurrences[example["dish_occurrence_id"]]
            items = [self.occurrences[item["occurrence_id"]] for item in example["items"]]
            signature = (
                dish_occ["label"],
                tuple(
                    sorted(
                        (
                            item["entity_id"],
                            original_quantity_signature(item.get("quantity")),
                        )
                        for item in items
                    )
                ),
            )
            if signature in candidates:
                continue
            candidates[signature] = {
                "dish_entity_id": dish_entity_id,
                "title": dish_occ["label"],
                "title_occurrence": dish_occ,
                "items": items,
                "blocks": [],
                "example": {
                    "example_id": example["id"],
                    "dish_occurrence_id": example["dish_occurrence_id"],
                    "page_physical": example["page_physical"],
                    "page_printed": example["page_printed"],
                    "meal_slot": example["meal_slot"],
                },
                "order": (100 + example["page_physical"], dish_occ["id"]),
            }
        ordered = sorted(candidates.values(), key=lambda candidate: candidate["order"])
        self._variant_candidates_cache = ordered
        return ordered

    def _evaluate_variant(
        self,
        candidate: dict,
        units: dict[str, str] | None = None,
        apply_approved: bool = True,
    ):
        units = units if units is not None else self.canonical_units
        app_ids = self.app_ingredient_by_entity
        items_result = []
        pending: list[str] = []
        seen_app_ids: set[str] = set()
        for occurrence in candidate["items"]:
            entity_id = occurrence.get("entity_id")
            label = occurrence.get("label", "")
            q = occurrence.get("quantity")
            converted = convert_quantity(q)
            app_ingredient = app_ids.get(entity_id)
            item_record = {
                "entity_id": entity_id,
                "label": label,
                "app_ingredient_id": app_ingredient,
                **original_quantity_record(q),
                "page_physical": occurrence.get("page_physical"),
                "occurrence_id": occurrence.get("id"),
            }
            items_result.append(item_record)
            if not converted[0]:
                pending.append(f"{converted[1]['code']}: {label} ({converted[1]['detail']})")
                continue
            payload = converted[1]
            if app_ingredient is None:
                pending.append(
                    f"ingredient_without_canonical_unit: {label} ({entity_id})"
                )
                continue
            canonical_unit = units.get(entity_id)
            if canonical_unit is None:
                pending.append(
                    f"ingredient_without_canonical_unit: {label} ({entity_id})"
                )
                continue
            if payload["family"] != canonical_unit:
                pending.append(
                    f"unit_mismatch: {label} ({q.get('raw')}; convertido a {payload['family']}, "
                    f"unidad canónica {canonical_unit})"
                )
                continue
            if app_ingredient in seen_app_ids:
                pending.append(f"duplicate_ingredient: {app_ingredient} ({label})")
                continue
            seen_app_ids.add(app_ingredient)
        return (not pending), items_result, pending

    def _variant_recipe_ingredients(self, items: list[dict]) -> list[dict]:
        result = []
        for item in items:
            if item.get("kind") != "exact":
                raise CatalogBuildError(
                    f"Cannot build operational recipe item for {item}"
                )
            converted = convert_quantity(
                {
                    "kind": "exact",
                    "raw": item.get("raw"),
                    "amount_fraction": item.get("amount_fraction"),
                    "unit": item.get("unit"),
                }
            )
            if not converted[0]:
                raise CatalogBuildError(
                    f"Cannot build operational recipe item for {item}"
                )
            result.append(
                {
                    "ingredient_id": item["app_ingredient_id"],
                    "quantity": converted[1]["amount"],
                    "unit": converted[1]["unit"],
                }
            )
        return result

    def _build_recipe_variants(self) -> None:
        candidates = self._collect_dish_variant_candidates()
        grouped: dict[str, list[dict]] = defaultdict(list)
        for candidate in candidates:
            grouped[candidate["dish_entity_id"]].append(candidate)
        # Preparation blocks (single documented menu block for a preparation).
        for menu in self.inventory["menus"]:
            for section, blocks in menu["sections"].items():
                for block in blocks:
                    if block["type"] != "preparation":
                        continue
                    dish_entity_id = block.get("dish_entity_id")
                    if not dish_entity_id:
                        continue
                    title_occ = self.occurrences[block["title_occurrence_id"]]
                    items = [
                        self.occurrences[occ_id]
                        for occ_id in block["occurrence_ids"]
                        if self.occurrences[occ_id]["record_type"]
                        in ("menu_item", "menu_preparation")
                        and occ_id != block["title_occurrence_id"]
                    ]
                    variant = {
                        "dish_entity_id": dish_entity_id,
                        "title": title_occ["label"],
                        "items": items,
                        "blocks": [
                            {
                                "menu_number": menu["number"],
                                "meal_slot": section,
                                "page_physical": menu["page_physical"],
                                "page_printed": menu["page_printed"],
                                "title_occurrence_id": block["title_occurrence_id"],
                                "occurrence_ids": list(block["occurrence_ids"]),
                            }
                        ],
                        "example": None,
                        "order": (menu["number"], block["block_index"], title_occ["id"]),
                    }
                    grouped[dish_entity_id].append(variant)

        for dish_entity_id in sorted(grouped):
            entity_is_dish = self.entities[dish_entity_id]["kind"] == "dish"
            approved_recipe_id = APPROVED_DISH_TO_RECIPE.get(dish_entity_id)
            variants = sorted(grouped[dish_entity_id], key=lambda v: v["order"])
            # Deduplicate by title + ingredient quantities (already keyed for menu
            # blocks; preparation/example additions are checked here too).
            unique_variants: list[dict] = []
            seen_keys = set()
            for variant in variants:
                key = (
                    variant["title"],
                    tuple(
                        sorted(
                            (
                                item["entity_id"],
                                original_quantity_signature(item.get("quantity")),
                            )
                            for item in variant["items"]
                        )
                    ),
                )
                if key in seen_keys:
                    continue
                seen_keys.add(key)
                unique_variants.append(variant)
            variants_out: list[dict] = []
            title_counts: Counter = Counter()
            next_ordinal = 1
            for variant in unique_variants:
                ok, items_result, pending = self._evaluate_variant(variant)
                title = variant["title"]
                title_counts[title] += 1
                display_title = title if title_counts[title] == 1 else f"{title} (variante {title_counts[title]})"
                # Approved entity coverage: skip duplicates/subsets, add distinct ones.
                app_recipe_id_value = None
                variant_status = "pending"
                if entity_is_dish and approved_recipe_id:
                    if ok:
                        signature = {
                            (item["ingredient_id"], item["quantity"], item["unit"])
                            for item in self._variant_recipe_ingredients(items_result)
                        }
                        approved_signature = APPROVED_RECIPE_INGREDIENTS[approved_recipe_id]
                        if signature == approved_signature:
                            app_recipe_id_value = approved_recipe_id
                            variant_status = "approved"
                            pending = []
                        elif signature.issubset(approved_signature):
                            app_recipe_id_value = approved_recipe_id
                            variant_status = "approved"
                            pending = []
                        else:
                            app_recipe_id_value = app_recipe_id(dish_entity_id, next_ordinal)
                            next_ordinal += 1
                            variant_status = "operational"
                    else:
                        variant_status = "pending"
                elif entity_is_dish:
                    if ok:
                        app_recipe_id_value = app_recipe_id(dish_entity_id, next_ordinal)
                        next_ordinal += 1
                        variant_status = "operational"
                else:
                    # Preparations stay as documented ingredients; the menu block
                    # is preserved with an explicit pending reason.
                    pending = list(pending)
                    pending.append(
                        "preparation_block_pending: preparación documentada como "
                        "ingrediente; el bloque de menú no genera receta operativa"
                    )
                    variant_status = "pending"
                variant_record = {
                    "title": display_title,
                    "source_title": title,
                    "app_recipe_id": app_recipe_id_value,
                    "status": variant_status,
                    "blocks": variant["blocks"],
                    "items": items_result,
                    "pending": sorted(set(pending)),
                }
                if variant["example"] is not None:
                    variant_record["example"] = variant["example"]
                variants_out.append(variant_record)
                if entity_is_dish and variant_status == "operational" and app_recipe_id_value:
                    self._register_new_recipe(
                        app_recipe_id_value,
                        dish_entity_id,
                        display_title,
                        variant,
                        items_result,
                    )
                if variant["example"] is not None:
                    example_id = variant["example"]["example_id"]
                    self.example_links[example_id] = app_recipe_id_value
            self.dish_variant_links[dish_entity_id] = variants_out

    def _register_new_recipe(
        self,
        recipe_id: str,
        dish_entity_id: str,
        display_title: str,
        variant: dict,
        items_result: list[dict],
    ) -> None:
        labels = []
        for item in items_result:
            label = item["label"].strip()
            if label and label.lower() not in [value.lower() for value in labels]:
                labels.append(label)
        page_physical = None
        page_printed = None
        source_parts = ["cartera_alimentacion_2024"]
        if variant["blocks"]:
            block = variant["blocks"][0]
            page_physical = block["page_physical"]
            page_printed = block["page_printed"]
            source_parts.extend(
                [
                    f"printed_page_{page_printed}",
                    f"pdf_page_{page_physical}",
                    f"menu_{block['menu_number']}",
                    block["meal_slot"],
                    dish_entity_id,
                    block["title_occurrence_id"],
                ]
            )
            context_text = f"menú {block['menu_number']}, {block['meal_slot']}"
        elif variant["example"] is not None:
            example = variant["example"]
            page_physical = example["page_physical"]
            page_printed = example["page_printed"]
            source_parts.extend(
                [
                    f"printed_page_{page_printed}",
                    f"pdf_page_{page_physical}",
                    example["example_id"],
                    dish_entity_id,
                    example["dish_occurrence_id"],
                ]
            )
            context_text = f"ejemplo de comida, {example['meal_slot']}"
        else:
            raise CatalogBuildError("Variant without block or example")
        ingredients = self._variant_recipe_ingredients(items_result)
        instructions = (
            f"Platillo documentado en la cartera ({context_text}) con: "
            f"{join_spanish(labels)}. La fuente no incluye pasos culinarios; "
            "redacción culinaria pendiente de revisión."
        )
        recipe = {
            "id": recipe_id,
            "name": display_title,
            "instructions": instructions,
            "base_servings": 1,
            "ingredients": ingredients,
            "source": ":".join(source_parts),
            "tags": ["source_cartera", "culinary_review_pending"],
        }
        self.new_recipes.append(recipe)
        self.new_recipe_pending[recipe_id] = [
            "revisión culinaria y del propietario pendiente"
        ]

    def _build_recipes(self) -> None:
        recipes = [copy.deepcopy(r) for r in APPROVED_RECIPES]
        by_id = {recipe["id"]: recipe for recipe in recipes}
        for recipe in sorted(self.new_recipes, key=lambda item: item["id"]):
            if recipe["id"] in by_id:
                raise CatalogBuildError(f"Duplicate recipe id: {recipe['id']}")
            by_id[recipe["id"]] = recipe
            recipes.append(recipe)
        # Validate every recipe against app ingredients.
        ingredient_ids = set(self.ingredient_by_id)
        for recipe in recipes:
            validate_app_id(recipe["id"])
            if recipe["id"] in APPROVED_RECIPE_IDS:
                continue
            for item in recipe["ingredients"]:
                if item["ingredient_id"] not in ingredient_ids:
                    raise CatalogBuildError(
                        f"Recipe {recipe['id']} references missing ingredient "
                        f"{item['ingredient_id']}"
                    )
                ingredient = self.ingredient_by_id[item["ingredient_id"]]
                if item["unit"] != ingredient["canonical_unit"]:
                    raise CatalogBuildError(
                        f"Unit mismatch in recipe {recipe['id']}: {item}"
                    )
            if recipe["base_servings"] <= 0:
                raise CatalogBuildError(f"Invalid base_servings in {recipe['id']}")
        self.app_recipes = recipes

    def _entity_direct_pages(self, entity_id: str) -> list[int]:
        entity = self.entities[entity_id]
        pages = []
        for ref in entity.get("occ_refs", []):
            pages.append(self.occurrences[ref]["page_physical"])
        for ref in entity.get("component_occ_refs", []):
            pages.append(self.occurrences[ref]["page_physical"])
        return sort_pages(pages)

    def _entity_direct_quantities(self, entity_id: str) -> list[dict]:
        entity = self.entities[entity_id]
        if entity["kind"] == "dish":
            return []
        component_only = not entity.get("occ_refs", [])
        refs = (
            entity.get("component_occ_refs", [])
            if component_only
            else entity.get("occ_refs", [])
        )
        grouped: dict[tuple, set[int]] = defaultdict(set)
        for ref in refs:
            occurrence = self.occurrences[ref]
            q = occurrence.get("quantity")
            record = original_quantity_record(q)
            key = (
                record.get("kind"),
                record.get("raw"),
                record.get("amount_fraction"),
                record.get("unit"),
            )
            grouped[key].add(occurrence["page_physical"])
        output = []
        for (kind, raw, amount_fraction, unit), pages in sorted(
            grouped.items(), key=lambda item: (str(item[0]), sorted(item[1]))
        ):
            record = {"kind": kind}
            if component_only:
                record["shared_component"] = True
            if raw is not None:
                record["raw"] = raw
            if amount_fraction is not None:
                record["amount_fraction"] = amount_fraction
            if unit is not None:
                record["unit"] = unit
            record["pages_physical"] = sorted(pages)
            output.append(record)
        return output

    def _build_documentary_entities(self) -> None:
        self.documentary_entities = []
        approved_entity_ids = set(APPROVED_ENTITY_TO_INGREDIENT) | set(
            APPROVED_DISH_TO_RECIPE
        )
        for entity_id in sorted(self.entities):
            entity = self.entities[entity_id]
            kind = entity["kind"]
            app_ingredient_id_value = self.app_ingredient_by_entity.get(entity_id)
            variants = self.dish_variant_links.get(entity_id, [])
            app_recipe_ids = []
            if entity_id in APPROVED_DISH_TO_RECIPE:
                app_recipe_ids.append(APPROVED_DISH_TO_RECIPE[entity_id])
            for variant in variants:
                if variant["app_recipe_id"] and variant["app_recipe_id"] not in app_recipe_ids:
                    app_recipe_ids.append(variant["app_recipe_id"])
            app_ids = []
            app_kind = None
            if app_ingredient_id_value:
                app_ids.append(app_ingredient_id_value)
                app_kind = "ingredient"
            if app_recipe_ids:
                for recipe_id in app_recipe_ids:
                    if recipe_id not in app_ids:
                        app_ids.append(recipe_id)
                app_kind = "recipe" if app_kind is None else "ingredient_recipe"

            pending: list[str] = []
            # Entity-level direct occurrence pending reasons.
            if kind in ("ingredient", "preparation", "beverage"):
                canonical = self.canonical_units.get(entity_id)
                self._collect_entity_direct_pending(entity_id, canonical, pending)
                if not app_ingredient_id_value:
                    pending.append(
                        "without_canonical_unit: sin unidad canónica utilizable; "
                        "no se incluye en ingredients.json"
                    )
                if not app_ingredient_id_value and not pending:
                    pending.append("sin cantidad ni unidad canónica documentada")
            # Variant pending reasons.
            for variant in variants:
                variant_pages = sorted(
                    {
                        block["page_physical"] for block in variant["blocks"]
                    }
                    | (
                        {variant["example"]["page_physical"]}
                        if variant.get("example")
                        else set()
                    )
                )
                pages_label = ", ".join(f"p.{page}" for page in variant_pages)
                for reason in variant["pending"]:
                    entry = f"{variant['title']} ({pages_label}): {reason}"
                    if entry not in pending:
                        pending.append(entry)
                if variant["status"] == "operational":
                    note = f"{variant['title']}: revisión culinaria y del propietario pendiente"
                    if note not in pending:
                        pending.append(note)
            # Review status: approved only when every app id is an original
            # approved entry and no variant needs review.
            if app_ids and all(
                app_id in APPROVED_INGREDIENT_IDS or app_id in APPROVED_RECIPE_IDS
                for app_id in app_ids
            ) and all(variant["status"] == "approved" for variant in variants):
                review_status = "approved"
            elif app_ids:
                review_status = "pending_review"
            else:
                review_status = "documentary_only"
            if review_status == "pending_review" and not any(
                "revisión" in reason.lower() for reason in pending
            ):
                pending.append("revisión culinaria y del propietario pendiente")
            if not app_ids and not pending:
                pending.append("sin datos operativos completos; revisión pendiente")
            pages = self._entity_direct_pages(entity_id)
            if not pages:
                pages = sort_pages(
                    block["page_physical"]
                    for variant in variants
                    for block in variant["blocks"]
                )
            record = {
                "entity_id": entity_id,
                "kind": kind,
                "name": entity["canonical_name"],
                "source_labels": list(entity.get("source_labels", [])),
                "aliases": list(entity.get("aliases", [])),
                "source_variants": list(entity.get("variants", [])),
                "app_kind": app_kind,
                "app_ids": app_ids,
                "review_status": review_status,
                "pages_physical": pages,
                "pages_printed": pages_printed_for(pages),
                "quantities": self._entity_direct_quantities(entity_id),
                "pending": sorted(set(pending)),
                "ambiguity_ids": sorted(entity.get("ambiguity_ids", [])),
                "occurrence_refs": list(entity.get("occ_refs", [])),
            }
            if entity.get("component_occ_refs"):
                record["component_occurrence_refs"] = list(entity["component_occ_refs"])
            if variants:
                record["recipe_variants"] = variants
            self.documentary_entities.append(record)

    def _build_documentary_examples(self) -> None:
        examples = []
        for example in self.inventory["examples"]:
            items = []
            for item in example["items"]:
                occurrence = self.occurrences[item["occurrence_id"]]
                record = {
                    "entity_id": item["entity_id"],
                    "label": item["label"],
                    **original_quantity_record(item.get("quantity")),
                    "page_physical": occurrence["page_physical"],
                    "occurrence_id": item["occurrence_id"],
                }
                app_ingredient = self.app_ingredient_by_entity.get(item["entity_id"])
                if app_ingredient:
                    record["app_ingredient_id"] = app_ingredient
                items.append(record)
            dish_entity = example.get("dish_entity_id")
            app_recipe = None
            if example["id"] in self.example_links:
                app_recipe = self.example_links[example["id"]]
            elif dish_entity in APPROVED_DISH_TO_RECIPE:
                app_recipe = APPROVED_DISH_TO_RECIPE[dish_entity]
            examples.append(
                {
                    "id": example["id"],
                    "page_physical": example["page_physical"],
                    "page_printed": example["page_printed"],
                    "meal_slot": example["meal_slot"],
                    "kind": example["kind"],
                    "dish_entity_id": dish_entity,
                    "dish_occurrence_id": example.get("dish_occurrence_id"),
                    "app_recipe_id": app_recipe,
                    "items": items,
                }
            )
        self.documentary_examples = examples

    def build(self) -> tuple[dict, dict, dict]:
        ingredients_doc = {
            "schema_version": SCHEMA_VERSION,
            "catalog_version": CATALOG_VERSION,
            "ingredients": self.app_ingredients,
        }
        recipes_doc = {
            "schema_version": SCHEMA_VERSION,
            "catalog_version": CATALOG_VERSION,
            "recipes": self.app_recipes,
        }
        block_counts = Counter(
            block["type"]
            for menu in self.inventory["menus"]
            for blocks in menu["sections"].values()
            for block in blocks
        )
        variant_status_counts = Counter(
            variant["status"]
            for variants in self.dish_variant_links.values()
            for variant in variants
        )
        documentary_doc = {
            "schema_version": SCHEMA_VERSION,
            "catalog_version": CATALOG_VERSION,
            "source_inventory_schema": self.inventory["schema_version"],
            "source_id": self.inventory["source_id"],
            "entity_count": len(self.documentary_entities),
            "app_counts": {
                "ingredients_total": len(self.app_ingredients),
                "ingredients_approved_original": len(APPROVED_INGREDIENTS),
                "ingredients_new": len(self.app_ingredients)
                - len(APPROVED_INGREDIENTS),
                "recipes_total": len(self.app_recipes),
                "recipes_approved_original": len(APPROVED_RECIPES),
                "recipes_new": len(self.app_recipes) - len(APPROVED_RECIPES),
            },
            "menu_block_summary": {
                "menus_total": len(self.inventory["menus"]),
                "blocks_total": sum(block_counts.values()),
                "blocks_by_type": dict(sorted(block_counts.items())),
                "unique_recipe_variants_total": sum(
                    len(variants) for variants in self.dish_variant_links.values()
                ),
                "variants_by_status": dict(sorted(variant_status_counts.items())),
            },
            "conversion_rules": {
                "volume_to_ml": dict(VOLUME_FACTORS_ML),
                "source_page_physical": 9,
                "mass_units": ["g"],
                "piece_units": ["piece"],
                "incompatible_units_pending": sorted(INCOMPATIBLE_UNITS),
                "non_representable_fractions": "se conservan sin redondear y no generan receta operativa",
                "volume_to_mass": "prohibida sin factor específico validado",
            },
            "entities": self.documentary_entities,
            "examples": self.documentary_examples,
            "ambiguities": [
                {
                    "id": item["id"],
                    "topic": item["topic"],
                    "pages_physical": item["pages_physical"],
                    "pages_printed": item["pages_printed"],
                    "description": item["description"],
                    "occurrence_refs": item.get("occurrence_refs", []),
                }
                for item in self.inventory["ambiguities"]
            ],
        }
        return ingredients_doc, recipes_doc, documentary_doc


def load_and_validate_inventory(path: Path) -> dict:
    inventory = json.loads(path.read_text(encoding="utf-8"))
    errors, _checks = validator.validate_inventory(inventory)
    if errors:
        raise CatalogBuildError(
            "Inventory validation failed:\n" + "\n".join(f"  - {e}" for e in errors[:20])
        )
    return inventory


def render_json(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2, sort_keys=False) + "\n"


def build_documents(inventory_path: Path) -> tuple[dict, dict, dict]:
    inventory = load_and_validate_inventory(inventory_path)
    builder = CatalogBuilder(inventory)
    return builder.build()


def build_to_directory(inventory_path: Path, output_dir: Path) -> dict[str, Path]:
    ingredients_doc, recipes_doc, documentary_doc = build_documents(inventory_path)
    output_dir.mkdir(parents=True, exist_ok=True)
    files = {
        "ingredients.json": output_dir / "ingredients.json",
        "recipes.json": output_dir / "recipes.json",
        "documentary.json": output_dir / "documentary.json",
    }
    contents = {
        "ingredients.json": render_json(ingredients_doc),
        "recipes.json": render_json(recipes_doc),
        # Documentary stays compact: one-space indentation reduces size while
        # remaining inspectable.
        "documentary.json": json.dumps(
            documentary_doc, ensure_ascii=False, indent=1, sort_keys=False
        )
        + "\n",
    }
    for name, path in files.items():
        path.write_text(contents[name], encoding="utf-8")
    return files


def check_committed(inventory_path: Path, output_dir: Path) -> list[str]:
    ingredients_doc, recipes_doc, documentary_doc = build_documents(inventory_path)
    expected = {
        "ingredients.json": render_json(ingredients_doc),
        "recipes.json": render_json(recipes_doc),
        "documentary.json": json.dumps(
            documentary_doc, ensure_ascii=False, indent=1, sort_keys=False
        )
        + "\n",
    }
    errors = []
    for name, content in expected.items():
        path = output_dir / name
        if not path.exists():
            errors.append(f"missing generated asset: {path}")
        elif path.read_text(encoding="utf-8") != content:
            errors.append(f"stale generated asset: {path}")
    return errors


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate app catalog v2 assets from cartera_inventory.json."
    )
    parser.add_argument("--inventory", type=Path, default=DEFAULT_INVENTORY)
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify committed assets match a deterministic rebuild without writing.",
    )
    args = parser.parse_args(argv)
    if args.check:
        errors = check_committed(args.inventory, args.output_dir)
        if errors:
            for error in errors:
                print(error, file=sys.stderr)
            return 1
        print("Generated catalog assets are up to date.")
        return 0
    try:
        files = build_to_directory(args.inventory, args.output_dir)
    except CatalogBuildError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    ingredients_doc = json.loads(files["ingredients.json"].read_text(encoding="utf-8"))
    recipes_doc = json.loads(files["recipes.json"].read_text(encoding="utf-8"))
    documentary_doc = json.loads(files["documentary.json"].read_text(encoding="utf-8"))
    print(
        "Built catalog v2: "
        f"{len(ingredients_doc['ingredients'])} ingredients, "
        f"{len(recipes_doc['recipes'])} recipes, "
        f"{documentary_doc['entity_count']} documentary entities."
    )
    for name, path in files.items():
        print(f"  {name}: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
