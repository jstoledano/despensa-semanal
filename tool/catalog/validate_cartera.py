#!/usr/bin/env python3
"""Validate the structured cartera inventory and optional source cross-checks.

Usage:
    python3 tool/catalog/validate_cartera.py
    python3 tool/catalog/validate_cartera.py --pdf /path/to/source.pdf --md /path/to/source.md
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent

ALLOWED_UNITS = {"g", "ml", "taza", "cucharada", "cucharadita", "pieza", "rebanada", "lata", "porcion", "vaso"}
ALLOWED_RECORD_TYPES = {
    "menu_dish", "menu_preparation", "menu_item", "menu_beverage", "menu_marker",
    "exchange_item", "example_dish", "example_item", "exchange_example",
    "food_group_example", "guidance_mention",
}
ALLOWED_OCC_KEYS = {
    "id", "record_type", "entity_id", "label", "page_physical", "page_printed",
    "context", "form", "quantity", "components", "related_entities", "source_note",
    "documented_subquantities", "documented_amount",
}
EXPECTED_EXCHANGE_COUNTS = {
    "verduras": 24, "frutas": 26, "alimentos_origen_animal": 21,
    "cereales": 24, "leche": 3, "leguminosas": 7, "aceites_y_grasas": 10,
}
EXPECTED_PAGES_BY_GROUP = {
    "verduras": 10, "frutas": 10, "alimentos_origen_animal": 11,
    "cereales": 11, "leche": 11, "leguminosas": 12, "aceites_y_grasas": 12,
}
EXPECTED_SECTIONS = ["desayuno", "colacion_matutina", "comida", "colacion_vespertina", "cena"]
GROUPED_DISHES_WITH_VARIANTS = {
    "dish:chayote_con_queso": {"Chayote con queso", "Chayotes al horno con queso"},
    "dish:huevo_a_la_mexicana": {"Huevo a la mexicana", "Huevos a la mexicana"},
    "dish:huevo_en_salsa_verde_con_nopales": {"Huevo en salsa verde con nopales", "Huevos ahogados en salsa verde con nopales"},
    "dish:omelette_de_espinacas": {"Omelette de espinaca", "Omelette de espinacas"},
    "dish:quesadilla_de_champinones": {"Quesadilla de champiñones", "Quesadillas de champiñones"},
    "dish:sandwich_de_queso": {"Sándwich de queso", "Sándwich de queso blanco"},
    "dish:sopes": {"Sopes", "Sopes de pollo"},
}
BANNED_STRINGS = [
    "Número de Seguridad Social",
    "Seguridad Social",
    "Sexo:",
    "Edad:",
    "Fecha de nacimiento",
    "CARTERA_ALIMENTACION_2024_DIGITAL",
    "GoogleDrive",
    "IMSS",
    "Secretaría de Salud",
    "Encontrarás información que",
    "Recuerda que",
    "Acude con el personal",
    "Toma agua simple antes",
    "Aprende a controlar tus emociones",
]


def norm_key(text: str) -> str:
    text = text.replace("½", " 1/2 ")
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch)).lower()
    text = re.sub(r"[^a-z0-9/]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def load_inventory(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def validate_quantity(q, ctx, errors, require_exact=False):
    if q is None:
        return
    if not isinstance(q, dict):
        errors.append(f"{ctx}: quantity must be object or null")
        return
    kind = q.get("kind")
    if kind == "to_taste":
        if q.get("amount") is not None or q.get("unit") is not None:
            errors.append(f"{ctx}: to_taste quantity must not carry amount/unit")
        return
    if kind != "exact":
        errors.append(f"{ctx}: unknown quantity kind {kind!r}")
        return
    amount = q.get("amount")
    if not isinstance(amount, (int, float)) or amount < 0:
        errors.append(f"{ctx}: invalid quantity amount {amount!r}")
    if not isinstance(q.get("amount_fraction"), str) or not q.get("amount_fraction"):
        errors.append(f"{ctx}: missing amount_fraction")
    if q.get("unit") not in ALLOWED_UNITS:
        errors.append(f"{ctx}: invalid unit {q.get('unit')!r}")
    if not isinstance(q.get("raw"), str) or not q.get("raw"):
        errors.append(f"{ctx}: missing quantity raw")
    if require_exact and kind != "exact":
        errors.append(f"{ctx}: exact quantity required")


def validate_inventory(inv: dict, *, check_source_pdf: Path | None = None, check_source_md: Path | None = None):
    errors: list[str] = []
    checks: list[str] = []

    def err(msg):
        errors.append(msg)

    required_top = [
        "schema_version", "source_id", "scope", "equivalence_basis", "pages", "indexes",
        "entities", "occurrences", "menus", "equivalences", "examples",
        "food_group_examples", "mentions", "ambiguities", "coverage",
    ]
    for k in required_top:
        if k not in inv:
            err(f"missing top-level key {k}")
    if inv.get("schema_version") != "cartera-inventory-1":
        err("unexpected schema_version")
    if inv.get("source_id") != "cartera_alimentacion_2024":
        err("unexpected source_id")
    if errors:
        return errors, checks

    # ---- pages ----
    pages = inv["pages"]
    if len(pages) != 46:
        err(f"expected 46 pages, got {len(pages)}")
    page_map = {}
    for i, p in enumerate(pages, 1):
        if p.get("page_physical") != i:
            err(f"pages sequence broken at {i}")
        page_map[i] = p
        expected_printed = i - 1 if 2 <= i <= 45 else None
        if p.get("page_printed") != expected_printed:
            err(f"page {i}: printed={p.get('page_printed')} expected {expected_printed}")
        if p.get("is_recipe") is not False:
            err(f"page {i}: is_recipe must be false")
    scope = inv["scope"]
    if scope.get("pages_total") != 46 or scope.get("full_recipes_found") != 0:
        err("scope page total / recipe count mismatch")
    scope_lists = [
        "recipe_like_pages_physical", "example_pages_physical", "exchange_pages_physical",
        "food_group_reference_pages_physical", "guidance_mention_pages_physical",
        "non_culinary_pages_physical",
    ]
    union = []
    for k in scope_lists:
        vals = scope.get(k)
        if not isinstance(vals, list) or any(v not in page_map for v in vals):
            err(f"scope.{k}: invalid page list")
        else:
            union.extend(vals)
    if sorted(union) != list(range(1, 47)) or len(union) != len(set(union)):
        err(f"scope page partition does not cover 1..46 exactly once: {sorted(union)}")
    if sorted(scope.get("privacy_excluded_pages_physical", [])) != [3, 45]:
        err("privacy_excluded_pages_physical must be [3, 45]")
    checks.append("pages 46 / printed numbering / scope partition")

    # ---- occurrences basic ----
    occs = inv["occurrences"]
    occ_by_id = {}
    for o in occs:
        oid = o.get("id")
        if not oid or oid in occ_by_id:
            err(f"duplicate/missing occurrence id {oid!r}")
            continue
        occ_by_id[oid] = o
        if set(o.keys()) - ALLOWED_OCC_KEYS:
            err(f"{oid}: unexpected occurrence keys {set(o.keys()) - ALLOWED_OCC_KEYS}")
        if o.get("record_type") not in ALLOWED_RECORD_TYPES:
            err(f"{oid}: invalid record_type {o.get('record_type')!r}")
        pno = o.get("page_physical")
        if pno not in page_map:
            err(f"{oid}: invalid page_physical {pno}")
            continue
        expected_printed = pno - 1 if 2 <= pno <= 45 else None
        if o.get("page_printed") != expected_printed:
            err(f"{oid}: page_printed mismatch")
        if not isinstance(o.get("context"), dict) or not o["context"].get("kind"):
            err(f"{oid}: missing context.kind")
        if not isinstance(o.get("label"), str) or not o["label"].strip():
            err(f"{oid}: missing label")
        if not isinstance(o.get("components", []), list) or not isinstance(o.get("related_entities", []), list):
            err(f"{oid}: components/related_entities must be lists")
        validate_quantity(o.get("quantity"), oid, errors)
        if o.get("record_type") == "menu_item" and o.get("quantity") is None and o.get("label") != "Té sin azúcar":
            # Only the explicitly documented unquantified tea is allowed to lack a quantity in menus.
            err(f"{oid}: menu_item without quantity ({o.get('label')!r})")
    if len(occs) != len(occ_by_id):
        err("occurrence ids are not unique")
    checks.append(f"occurrences {len(occs)} structural checks")

    # ---- entities ----
    entities = inv["entities"]
    if not isinstance(entities, dict):
        err("entities must be an object")
        return errors, checks
    allowed_kinds = {"dish", "preparation", "ingredient", "beverage"}
    allowed_categories = {
        None, "vegetable", "fruit", "cereal", "legume", "animal_protein", "dairy",
        "fat", "condiment", "mixture", "beverage", "other",
    }
    occs_by_entity = defaultdict(list)
    comp_occs_by_entity = defaultdict(list)
    for oid, o in occ_by_id.items():
        if o.get("entity_id"):
            occs_by_entity[o["entity_id"]].append(oid)
        for comp in o.get("components", []):
            comp_occs_by_entity[comp].append(oid)
    for eid, e in entities.items():
        if e.get("id") != eid:
            err(f"entity key/id mismatch {eid}")
        if e.get("kind") not in allowed_kinds:
            err(f"{eid}: invalid kind {e.get('kind')!r}")
        if e.get("category") not in allowed_categories:
            err(f"{eid}: invalid category {e.get('category')!r}")
        if not isinstance(e.get("canonical_name"), str) or not e["canonical_name"]:
            err(f"{eid}: missing canonical_name")
        for comp in e.get("components", []):
            if comp not in entities:
                err(f"{eid}: unknown component {comp}")
        if sorted(e.get("occ_refs", [])) != sorted(occs_by_entity.get(eid, [])):
            err(f"{eid}: occ_refs mismatch")
        if sorted(e.get("component_occ_refs", [])) != sorted(comp_occs_by_entity.get(eid, [])):
            err(f"{eid}: component_occ_refs mismatch")
        if not (e.get("occ_refs") or e.get("component_occ_refs") or e.get("equivalence_refs")):
            err(f"{eid}: entity has no occurrences/equivalence refs")
        if not isinstance(e.get("source_labels"), list):
            err(f"{eid}: missing source_labels")
        if e.get("occ_refs") and not e.get("source_labels"):
            err(f"{eid}: source_labels empty despite occurrences")
        if not isinstance(e.get("ambiguity_ids"), list):
            err(f"{eid}: ambiguity_ids must be list")
    for oid, o in occ_by_id.items():
        eid = o.get("entity_id")
        if eid is None:
            rt = o.get("record_type")
            if rt == "menu_marker":
                pass
            elif rt == "guidance_mention" and o.get("context", {}).get("food_group"):
                pass
            else:
                err(f"{oid}: only menu markers or food-group mentions may lack entity_id")
        elif eid not in entities:
            err(f"{oid}: unknown entity {eid}")
        for comp in o.get("components", []):
            if comp not in entities:
                err(f"{oid}: unknown component {comp}")
        for rel in o.get("related_entities", []):
            if rel not in entities:
                err(f"{oid}: unknown related entity {rel}")
    checks.append(f"entities {len(entities)} reference integrity")

    # ---- pages occurrence counts ----
    occ_by_page = defaultdict(list)
    for oid, o in occ_by_id.items():
        occ_by_page[o["page_physical"]].append(oid)
    for pno, p in page_map.items():
        if sorted(p.get("occurrence_refs", [])) != sorted(occ_by_page.get(pno, [])):
            err(f"page {pno}: occurrence_refs/count mismatch")
        if p.get("occurrence_count") != len(occ_by_page.get(pno, [])):
            err(f"page {pno}: occurrence_count mismatch")
    for pno in (1, 3, 45, 46):
        if occ_by_page.get(pno):
            err(f"page {pno}: must have no extracted occurrences (blank/privacy)")
    checks.append("page occurrence counts / privacy pages empty")

    # ---- menus ----
    menus = inv["menus"]
    if len(menus) != 28:
        err(f"expected 28 menus, got {len(menus)}")
    if [m.get("number") for m in menus] != list(range(1, 29)):
        err("menu numbers must be 1..28 in order")
    menu_blocks = 0
    for m in menus:
        num = m.get("number")
        pno = m.get("page_physical")
        expected_pno = 16 + (num - 1) // 2
        expected_col = "left" if num % 2 == 1 else "right"
        if pno != expected_pno:
            err(f"menu {num}: page {pno} expected {expected_pno}")
        if m.get("page_printed") != expected_pno - 1:
            err(f"menu {num}: printed page mismatch")
        if m.get("column") != expected_col:
            err(f"menu {num}: column {m.get('column')} expected {expected_col}")
        secs = m.get("sections", {})
        if list(secs.keys()) != EXPECTED_SECTIONS:
            err(f"menu {num}: sections order/keys mismatch {list(secs.keys())}")
        for sec in EXPECTED_SECTIONS:
            blocks = secs.get(sec)
            if not isinstance(blocks, list) or not blocks:
                err(f"menu {num} {sec}: empty/no blocks")
                continue
            for bidx, b in enumerate(blocks):
                menu_blocks += 1
                refs = b.get("occurrence_ids")
                if not isinstance(refs, list) or not refs:
                    err(f"menu {num} {sec} block {bidx}: no occurrence_ids")
                    continue
                for oid in refs:
                    if oid not in occ_by_id:
                        err(f"menu {num} {sec} block {bidx}: unknown occurrence {oid}")
                        continue
                    o = occ_by_id[oid]
                    ctx = o.get("context", {})
                    if ctx.get("kind") != "menu":
                        err(f"{oid}: menu context kind mismatch")
                    if ctx.get("menu_number") != num or ctx.get("meal_slot") != sec or ctx.get("menu_column") != expected_col:
                        err(f"{oid}: menu context mismatch")
                    if ctx.get("block_index") != bidx:
                        err(f"{oid}: block_index mismatch")
                    if o["page_physical"] != pno:
                        err(f"{oid}: page mismatch with menu")
                if b.get("dish_entity_id") and b["dish_entity_id"] not in entities:
                    err(f"menu {num} {sec} block {bidx}: unknown dish entity")
                if b.get("type") in ("dish", "preparation"):
                    if not b.get("dish_entity_id") or not b.get("title_occurrence_id"):
                        err(f"menu {num} {sec} block {bidx}: missing dish/prep title linkage")
                    elif b["title_occurrence_id"] not in refs:
                        err(f"menu {num} {sec} block {bidx}: title occurrence not in block refs")
    checks.append(f"menus 28 / sections 140 / blocks {menu_blocks}")

    # ---- exchange list ----
    ex = inv["equivalences"]["exchange_list"]
    if len(ex) != sum(EXPECTED_EXCHANGE_COUNTS.values()):
        err(f"expected 115 exchange rows, got {len(ex)}")
    group_counts = Counter(r.get("group") for r in ex)
    if dict(sorted(group_counts.items())) != dict(sorted(EXPECTED_EXCHANGE_COUNTS.items())):
        err(f"exchange group counts mismatch: {dict(group_counts)}")
    row_ids = set()
    rows_by_group = defaultdict(list)
    for r in ex:
        rid = r.get("id")
        if not rid or rid in row_ids:
            err(f"duplicate/missing exchange row id {rid!r}")
            continue
        row_ids.add(rid)
        g = r.get("group")
        if g not in EXPECTED_EXCHANGE_COUNTS:
            err(f"{rid}: unknown group {g}")
            continue
        rows_by_group[g].append(r)
        if r.get("page_physical") != EXPECTED_PAGES_BY_GROUP[g]:
            err(f"{rid}: page mismatch")
        if r.get("page_printed") != EXPECTED_PAGES_BY_GROUP[g] - 1:
            err(f"{rid}: printed page mismatch")
        if r.get("entity_id") not in entities:
            err(f"{rid}: unknown entity {r.get('entity_id')}")
        validate_quantity(r.get("quantity"), rid, errors, require_exact=True)
        occ = occ_by_id.get(r.get("occurrence_id"))
        if not occ:
            err(f"{rid}: missing occurrence")
        else:
            if occ.get("label") != r.get("item"):
                err(f"{rid}: occurrence label mismatch")
            if occ.get("context", {}).get("kind") != "exchange_table":
                err(f"{rid}: context kind mismatch")
            if occ.get("context", {}).get("table_group") != g:
                err(f"{rid}: table_group mismatch")
            if occ.get("context", {}).get("row_index") != r.get("row_index"):
                err(f"{rid}: row_index mismatch")
            if occ.get("quantity") != r.get("quantity"):
                err(f"{rid}: occurrence quantity mismatch")
        if r.get("entity_id") in entities and r.get("item") not in entities[r["entity_id"]]["source_labels"]:
            err(f"{rid}: item not in entity source_labels")
    for g, expected_n in EXPECTED_EXCHANGE_COUNTS.items():
        rows = rows_by_group.get(g, [])
        if len(rows) != expected_n:
            err(f"group {g}: expected {expected_n} rows, got {len(rows)}")
        if sorted(r.get("row_index") for r in rows) != list(range(1, expected_n + 1)):
            err(f"group {g}: row_index not contiguous")
    basis = inv["equivalence_basis"]
    if basis.get("code") != "sistema_mexicano_alimentos_equivalentes_5a_edicion" or basis.get("pages_physical") != [10, 11, 12]:
        err("unexpected equivalence_basis")
    checks.append("exchange list 115 rows / 7 groups / columns")

    # ---- examples / hand measures / portions ----
    eq = inv["equivalences"]
    hand = eq["hand_portions"]
    home = eq["home_measures"]
    examples = inv["examples"]
    if len(hand) != 7:
        err(f"expected 7 hand portions, got {len(hand)}")
    if len(home) != 3:
        err(f"expected 3 home measures, got {len(home)}")
    if len(examples) != 8 or sum(1 for e in examples if e.get("dish_entity_id")) != 3:
        err("expected 8 example groups with 3 example dishes")
    if len(eq["meal_portions"]) != 5 or len(eq["extra_portions"]) != 3:
        err("expected 5 meal portion recommendations and 3 extra portion guidance entries")
    if len(eq["substitution_examples"]) != 1:
        err("expected 1 substitution example")
    for h in hand:
        if h.get("page_physical") != 9:
            err("hand portion page must be 9")
    if {h["measure"] for h in hand} != {
        "2 palmas ahuecadas", "1 puño", "1 pulgar",
        "1/3 de palma con el grosor del meñique", "1/2 puño", "la palma completa",
    } or len([h for h in hand if h["measure"] == "1 puño"]) != 2:
        err("hand portions set mismatch")
    half_fist = [h for h in hand if h["measure"] == "1/2 puño"][0]
    if half_fist.get("equivalent_ml") != 120 or half_fist.get("quantity", {}).get("amount") != 0.5:
        err("half fist hand portion mismatch")
    palm = [h for h in hand if h["measure"] == "la palma completa"][0]
    if palm.get("equivalent_grams") is not None:
        err("full palm must not invent grams")
    if {m["measure"]: m["ml"] for m in home} != {"taza": 240, "cucharada": 15, "cucharadita": 5}:
        err("home measures mismatch")
    if not any(h.get("equivalent_grams") == 30 for h in hand):
        err("missing documented 30 g/one-third palm")
    if not any(h.get("equivalent_ml") == 120 for h in hand):
        err("missing documented 120 ml/half fist")
    sub = eq["substitution_examples"][0]
    if (sub["from"]["entity_id"], sub["from"]["quantity"]["amount"], sub["from"]["quantity"]["unit"]) != ("ing:manzana", 1, "pieza"):
        err("substitution from mismatch")
    if (sub["to"]["entity_id"], sub["to"]["quantity"]["amount"], sub["to"]["quantity"]["unit"]) != ("ing:papaya", 1, "taza"):
        err("substitution to mismatch")
    for e in examples:
        if e.get("dish_entity_id") and e["dish_entity_id"] not in entities:
            err(f"example {e.get('id')}: unknown dish entity")
        for it in e.get("items", []):
            if it.get("entity_id") not in entities:
                err(f"example {e.get('id')}: unknown item entity")
            if it.get("occurrence_id") not in occ_by_id:
                err(f"example {e.get('id')}: missing item occurrence")
    checks.append("examples 8 / hand 7 / home 3 / portions 5+3 / substitution 1")

    # ---- food group examples and mentions ----
    fg = inv["food_group_examples"]
    if len(fg) != 34:
        err(f"expected 34 food group examples, got {len(fg)}")
    for g in fg:
        if g.get("page_physical") not in (7, 8):
            err("food group example page must be 7 or 8")
        if g.get("entity_id") not in entities:
            err(f"food group example unknown entity {g.get('entity_id')}")
    mentions = inv["mentions"]
    if len(mentions) != 71:
        err(f"expected 71 guidance mentions, got {len(mentions)}")
    for m in mentions:
        if m.get("page_physical") not in page_map:
            err("mention page invalid")
        if m.get("entity_id") is not None and m["entity_id"] not in entities:
            err(f"mention unknown entity {m.get('entity_id')}")
        if m.get("occurrence_id") not in occ_by_id:
            err("mention missing occurrence")
    checks.append("food group examples 34 / guidance mentions 71")

    # ---- indexes & entities consistency ----
    idx = inv["indexes"]
    expected_index = {
        "dishes": sorted(eid for eid, e in entities.items() if e["kind"] == "dish"),
        "preparations": sorted(eid for eid, e in entities.items() if e["kind"] == "preparation" or "preparation" in e["roles"]),
        "beverages": sorted(eid for eid, e in entities.items() if e["kind"] == "beverage" or "beverage" in e["roles"]),
        "garnishes": sorted(eid for eid, e in entities.items() if "garnish" in e["roles"]),
        "ingredients": sorted(eid for eid, e in entities.items() if e["kind"] in ("ingredient", "preparation") or "ingredient" in e["roles"]),
    }
    for k, expected in expected_index.items():
        if sorted(idx.get(k, [])) != expected:
            err(f"indexes.{k} mismatch")
    for eid in ALLOWED_OCC_KEYS:
        pass
    explicit_garnishes = [oid for oid, o in occ_by_id.items() if o.get("context", {}).get("garnish_explicit")]
    if len(explicit_garnishes) != 1 or occ_by_id[explicit_garnishes[0]]["entity_id"] != "prep:ensalada_de_verduras_mixtas":
        err("explicit garnish occurrence mismatch")
    checks.append("indexes consistent with entities / explicit garnish")

    # ---- ambiguities ----
    ambs = inv["ambiguities"]
    if len(ambs) != 25:
        err(f"expected 25 ambiguities, got {len(ambs)}")
    amb_ids = set()
    for a in ambs:
        aid = a.get("id")
        if not aid or aid in amb_ids:
            err(f"duplicate/missing ambiguity id {aid!r}")
            continue
        amb_ids.add(aid)
        if not a.get("topic") or not a.get("description"):
            err(f"{aid}: missing topic/description")
        for p in a.get("pages_physical", []):
            if p not in page_map:
                err(f"{aid}: invalid page {p}")
        for oid in a.get("occurrence_refs", []):
            if oid not in occ_by_id:
                err(f"{aid}: unknown occurrence {oid}")
        if a.get("occurrence_refs"):
            actual_pages = sorted({occ_by_id[oid]["page_physical"] for oid in a["occurrence_refs"]})
            if a.get("pages_physical") != actual_pages:
                err(f"{aid}: pages_physical not derived from refs")
    for eid, e in entities.items():
        for aid in e.get("ambiguity_ids", []):
            if aid not in amb_ids:
                err(f"{eid}: unknown ambiguity id {aid}")
    checks.append(f"ambiguities {len(ambs)} / references")

    # ---- coverage consistency ----
    cov = inv["coverage"]
    actual_counts = {
        "pages_total": len(pages),
        "pages_with_text": sum(1 for p in pages if p["page_physical"] not in (1, 46)),
        "menus_total": len(menus),
        "menu_sections_total": sum(len(m["sections"]) for m in menus),
        "menu_blocks_total": menu_blocks,
        "exchange_rows_total": len(ex),
        "exchange_rows_by_group": dict(sorted(group_counts.items())),
        "example_groups_total": len(examples),
        "example_dishes_total": sum(1 for e in examples if e.get("dish_entity_id")),
        "substitution_examples_total": len(eq["substitution_examples"]),
        "food_group_examples_total": len(fg),
        "hand_portions_total": len(hand),
        "home_measures_total": len(home),
        "meal_portion_recommendations_total": len(eq["meal_portions"]),
        "extra_portion_guidance_total": len(eq["extra_portions"]),
        "guidance_mentions_total": len(mentions),
        "occurrences_total": len(occs),
        "occurrences_by_record_type": dict(sorted(Counter(o["record_type"] for o in occs).items())),
        "entities_total": len(entities),
        "entities_by_kind": dict(sorted(Counter(e["kind"] for e in entities.values()).items())),
        "index_counts": {k: len(v) for k, v in idx.items()},
        "distinct_source_dish_titles": len({o["label"] for o in occs if o["record_type"] == "menu_dish"}),
        "ambiguities_total": len(ambs),
    }
    for k, v in actual_counts.items():
        if cov.get(k) != v:
            err(f"coverage.{k} mismatch: {cov.get(k)!r} != {v!r}")
    audit = cov.get("audit_summary", {})
    if audit.get("unmatched_units") != 0:
        err("audit_summary.unmatched_units must be 0")
    expected_audit_units = menu_blocks + len(ex)
    if audit.get("units_checked") != expected_audit_units or audit.get("units_parsed") != expected_audit_units:
        err(f"audit units mismatch: {audit} expected {expected_audit_units}")
    page_audit = {int(k): v for k, v in cov.get("page_audit", {}).items()}
    for pno in range(16, 30):
        if pno not in page_audit:
            err(f"missing menu page audit {pno}")
        else:
            if page_audit[pno].get("parsed_blocks") != page_audit[pno].get("source_blocks"):
                err(f"page {pno}: menu block audit mismatch")
            blocks_on_page = sum(
                len(blocks)
                for m in menus if m.get("page_physical") == pno
                for blocks in m.get("sections", {}).values()
            )
            if page_audit[pno].get("source_blocks") != blocks_on_page:
                err(f"page {pno}: audit blocks {page_audit[pno].get('source_blocks')} != {blocks_on_page}")
    for pno in (10, 11, 12):
        if pno not in page_audit:
            err(f"missing exchange page audit {pno}")
        else:
            audited = {k[len("exchange_"):]: v for k, v in page_audit[pno].items() if k.startswith("exchange_")}
            expected_rows = {g: n for g, n in group_counts.items() if EXPECTED_PAGES_BY_GROUP.get(g) == pno}
            if audited != expected_rows:
                err(f"page {pno}: exchange audit {audited} != {expected_rows}")
    checks.append("coverage counters / audit unmatched 0")

    # ---- grouped variants and aliases ----
    for did, labels in GROUPED_DISHES_WITH_VARIANTS.items():
        ent = entities.get(did)
        if not ent:
            err(f"missing grouped dish {did}")
            continue
        if not labels.issubset(set(ent.get("source_labels", []))):
            err(f"{did}: variants not preserved {ent.get('source_labels')}")
    if entities["ing:mandarina"]["source_labels"].count("Tangerina") != 1:
        err("tangerina alias/variant not preserved")
    for variant in ("entera", "rebanada"):
        if variant not in entities["ing:fresa"]["variants"]:
            err(f"fresa variant {variant} missing")
    for pid in ("ing:platano", "ing:platano_dominico", "ing:platano_tabasco"):
        if pid not in entities:
            err(f"missing distinct plantain entity {pid}")
    if entities["ing:platano"]["source_labels"] == entities["ing:platano_dominico"]["source_labels"]:
        err("plantain varieties wrongly merged")
    # Shared quantities and compound lines.
    formulas = [o for o in occs if o.get("entity_id") == "ing:mezcla_jitomate_cebolla"]
    if not any(isinstance(o.get("quantity"), dict) and o["quantity"].get("unit") == "taza" for o in formulas):
        err("missing shared-quantity compound mixture")
    if not any(o.get("entity_id") == "prep:ensalada_de_verduras_mixtas" and o.get("documented_subquantities") for o in occs):
        err("missing salad compound subquantities")
    checks.append("duplicate grouping / variants / shared quantities")

    # ---- privacy and no-expressive-text-ish controls ----
    raw = json.dumps(inv, ensure_ascii=False)
    for banned in BANNED_STRINGS:
        if banned in raw:
            err(f"banned personal/source/prose string present: {banned!r}")
    def scan_keys(obj, path="$"):
        if isinstance(obj, dict):
            for k, v in obj.items():
                if k in ("instructions", "steps", "method", "procedure"):
                    err(f"unexpected instruction key at {path}.{k}")
                scan_keys(v, f"{path}.{k}")
        elif isinstance(obj, list):
            for i, v in enumerate(obj):
                scan_keys(v, f"{path}[{i}]")
    scan_keys(inv)
    checks.append("privacy/source/instruction controls")

    # ---- optional source PDF deterministic rebuild ----
    if check_source_pdf is not None:
        if not check_source_pdf.exists():
            err(f"source PDF not found: {check_source_pdf}")
        else:
            try:
                sys.path.insert(0, str(HERE))
                import extract_cartera as extractor
                rebuilt = extractor.build_inventory(check_source_pdf)
                expected_text = json.dumps(rebuilt, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
                committed_text = (HERE / "cartera_inventory.json").read_text(encoding="utf-8")
                if expected_text != committed_text:
                    err("PDF rebuild differs from committed inventory (stale or non-deterministic)")
                else:
                    checks.append("PDF rebuild deterministic and matches committed inventory")
            except Exception as exc:  # noqa: BLE001
                err(f"PDF rebuild failed: {exc}")

    # ---- optional Markdown cross-check ----
    if check_source_md is not None:
        if not check_source_md.exists():
            err(f"source MD not found: {check_source_md}")
        else:
            md_text = check_source_md.read_text(encoding="utf-8")
            lines = [l.strip() for l in md_text.splitlines()]
            expected = 1
            for l in lines:
                if re.fullmatch(r"\d{1,2}", l) and int(l) == expected:
                    expected += 1
            if expected != 45:
                err(f"MD printed page markers 1..44 not found in order (stopped at {expected})")
            md_tokens = set(norm_key(md_text).split())
            labels = set()
            for o in occs:
                if o["record_type"] in (
                    "menu_dish", "menu_item", "menu_preparation", "menu_beverage",
                    "exchange_item", "example_dish", "example_item", "exchange_example",
                ):
                    labels.add(o["label"])
            missing = []
            for lbl in sorted(labels):
                for tok in norm_key(lbl).split():
                    if len(tok) > 2 and tok not in md_tokens:
                        missing.append((lbl, tok))
            if missing:
                err(f"MD missing tokens from {len(missing)} labels, sample: {missing[:5]}")
            else:
                checks.append(f"MD cross-check: 44 page markers / {len(labels)} labels tokens present")

    return errors, checks


def main(argv=None):
    parser = argparse.ArgumentParser(description="Validate cartera inventory JSON.")
    parser.add_argument("--inventory", type=Path, default=HERE / "cartera_inventory.json")
    parser.add_argument("--pdf", type=Path, default=None, help="Optional local PDF for deterministic rebuild check")
    parser.add_argument("--md", type=Path, default=None, help="Optional local MD for supplementary cross-check")
    args = parser.parse_args(argv)
    inv = load_inventory(args.inventory)
    errors, checks = validate_inventory(inv, check_source_pdf=args.pdf, check_source_md=args.md)
    cov = inv.get("coverage", {})
    print("Cartera inventory validation")
    print(f"  inventory: {args.inventory}")
    print(f"  pages: {cov.get('pages_total')} (menus: {cov.get('menus_total')}, menu blocks: {cov.get('menu_blocks_total')}, "
          f"exchange rows: {cov.get('exchange_rows_total')})")
    print(f"  occurrences: {cov.get('occurrences_total')} | entities: {cov.get('entities_total')} "
          f"(dishes {cov.get('index_counts', {}).get('dishes')}, preparations {cov.get('index_counts', {}).get('preparations')}, "
          f"beverages {cov.get('index_counts', {}).get('beverages')}, garnishes {cov.get('index_counts', {}).get('garnishes')}, "
          f"ingredients {cov.get('index_counts', {}).get('ingredients')})")
    print(f"  examples: {cov.get('example_groups_total')} groups ({cov.get('example_dishes_total')} dishes) | "
          f"hand portions: {cov.get('hand_portions_total')} | home measures: {cov.get('home_measures_total')} | "
          f"food group examples: {cov.get('food_group_examples_total')} | mentions: {cov.get('guidance_mentions_total')}")
    print(f"  ambiguities: {cov.get('ambiguities_total')} | audit unmatched: {cov.get('audit_summary', {}).get('unmatched_units')}")
    for c in checks:
        print(f"  OK  {c}")
    if errors:
        print(f"FAILED ({len(errors)} errors):")
        for e in errors[:40]:
            print(f"  - {e}")
        return 1
    print(f"PASSED ({len(checks)} control groups)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
