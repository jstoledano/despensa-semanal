#!/usr/bin/env python3
"""Extract a structured, normalized culinary inventory from the local cartera PDF.

The PDF is parsed with pdftotext -bbox-layout so that the two menu columns and
exchange tables are separated by coordinates instead of relying on layout text
(which mixes columns). Only culinary facts (names, quantities, page references
and context) are emitted. No instructions, prose, personal data or source file
paths are stored in the inventory.

Usage:
    python3 tool/catalog/extract_cartera.py \
        --pdf /path/to/CARTERA_ALIMENTACION_2024_DIGITAL.pdf \
        --output tool/catalog/cartera_inventory.json
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tempfile
import unicodedata
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path

SCHEMA_VERSION = "cartera-inventory-1"
SOURCE_ID = "cartera_alimentacion_2024"

PAGE_PLAN = {
    1: ("cover_image", "image_only", "none"),
    2: ("intro_health_general", "non_recipe", "none"),
    3: ("personal_data_form_and_imc", "non_recipe_privacy_excluded", "none"),
    4: ("imc_and_waist_measure", "non_recipe", "none"),
    5: ("weight_goal_record", "non_recipe", "none"),
    6: ("healthy_habits", "guidance_mention", "layout"),
    7: ("food_groups_part_1", "food_group_reference", "layout"),
    8: ("food_groups_part_2", "food_group_reference", "layout"),
    9: ("hand_portion_and_home_measures", "equivalence_reference", "layout"),
    10: ("exchange_list_vegetables_fruits", "exchange_table", "bbox"),
    11: ("exchange_list_animal_cereals_milk", "exchange_table", "bbox"),
    12: ("exchange_list_legumes_fats", "exchange_table", "bbox"),
    13: ("meal_portions_and_examples_part_1", "meal_example", "layout"),
    14: ("meal_portions_and_examples_part_2", "meal_example", "layout"),
    15: ("portion_guidance_and_exchange_example", "guidance_and_example", "layout"),
    16: ("menu_plan_menus_1_2", "menu_plan", "bbox_columns"),
    17: ("menu_plan_menus_3_4", "menu_plan", "bbox_columns"),
    18: ("menu_plan_menus_5_6", "menu_plan", "bbox_columns"),
    19: ("menu_plan_menus_7_8", "menu_plan", "bbox_columns"),
    20: ("menu_plan_menus_9_10", "menu_plan", "bbox_columns"),
    21: ("menu_plan_menus_11_12", "menu_plan", "bbox_columns"),
    22: ("menu_plan_menus_13_14", "menu_plan", "bbox_columns"),
    23: ("menu_plan_menus_15_16", "menu_plan", "bbox_columns"),
    24: ("menu_plan_menus_17_18", "menu_plan", "bbox_columns"),
    25: ("menu_plan_menus_19_20", "menu_plan", "bbox_columns"),
    26: ("menu_plan_menus_21_22", "menu_plan", "bbox_columns"),
    27: ("menu_plan_menus_23_24", "menu_plan", "bbox_columns"),
    28: ("menu_plan_menus_25_26", "menu_plan", "bbox_columns"),
    29: ("menu_plan_menus_27_28", "menu_plan", "bbox_columns"),
    30: ("exercise_action", "non_recipe", "none"),
    31: ("exercise_recommendations", "guidance_mention", "layout"),
    32: ("exercise_warmup", "non_recipe", "none"),
    33: ("exercise_cooldown_intensity", "non_recipe", "none"),
    34: ("exercise_program_weeks_1_4", "non_recipe", "none"),
    35: ("exercise_program_weeks_5_8", "non_recipe", "none"),
    36: ("water_consumption", "guidance_mention", "layout"),
    37: ("hydration_and_ultraprocessed_foods", "guidance_mention", "layout"),
    38: ("warning_labels_part_1", "non_recipe", "none"),
    39: ("warning_labels_part_2", "guidance_mention", "layout"),
    40: ("summary_recommendations_part_1", "guidance_mention", "layout"),
    41: ("summary_recommendations_part_2", "guidance_mention", "layout"),
    42: ("weight_tips_part_1", "guidance_mention", "layout"),
    43: ("weight_tips_part_2", "guidance_mention", "layout"),
    44: ("weight_tips_part_3", "non_recipe", "none"),
    45: ("closing_blank_name_line", "non_recipe_privacy_excluded", "none"),
    46: ("back_cover_image", "image_only", "none"),
}

SECTION_ORDER = ["desayuno", "colacion_matutina", "comida", "colacion_vespertina", "cena"]
SECTION_LABELS = {
    "Desayuno": "desayuno",
    "CM": "colacion_matutina",
    "Comida": "comida",
    "CV": "colacion_vespertina",
    "Cena": "cena",
}

UNIT_CANON = {
    "taza": "taza",
    "tazas": "taza",
    "cucharada": "cucharada",
    "cucharadas": "cucharada",
    "cucharadita": "cucharadita",
    "cucharaditas": "cucharadita",
    "pieza": "pieza",
    "piezas": "pieza",
    "rebanada": "rebanada",
    "rebanadas": "rebanada",
    "lata": "lata",
    "latas": "lata",
    "g": "g",
    "ml": "ml",
    "porcion": "porcion",
    "porciones": "porcion",
    "vaso": "vaso",
    "vasos": "vaso",
}

# ---------------------------------------------------------------------------
# Curated entity definitions
# ---------------------------------------------------------------------------

def slug(text: str) -> str:
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.lower()
    text = re.sub(r"[^a-z0-9]+", "_", text).strip("_")
    return text


def norm_key(text: str) -> str:
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.lower()
    text = text.replace("½", " 1/2 ").replace("–", "-").replace("—", "-")
    text = re.sub(r"[^a-z0-9/]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


# id -> (canonical name, kind, category, roles, tags, aliases, components)
# kind: dish | preparation | ingredient | beverage
ENTITY_DEFS = {
    # --- dishes (menu titles and documented meal examples) ---
    "dish:alambre_de_pollo": ("Alambre de pollo", "dish", None, ["dish"], [], [], []),
    "dish:alambre_de_res": ("Alambre de res", "dish", None, ["dish"], [], [], []),
    "dish:albondigas_de_pollo": ("Albóndigas de pollo", "dish", None, ["dish"], [], [], []),
    "dish:arroz_con_verdura": ("Arroz con verdura", "dish", None, ["dish"], [], [], []),
    "dish:avena": ("Avena", "dish", None, ["dish"], [], [], []),
    "dish:bistec_de_res_a_la_mexicana": ("Bistec de res a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:bistec_en_salsa_verde": ("Bistec en salsa verde", "dish", None, ["dish", "example"], [], [], []),
    "dish:bistec_encebollado": ("Bistec encebollado", "dish", None, ["dish"], [], [], []),
    "dish:calabacitas_a_la_mexicana": ("Calabacitas a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:calabazas_rellenas_de_queso": ("Calabazas rellenas de queso", "dish", None, ["dish"], [], [], []),
    "dish:caldo_de_haba": ("Caldo de haba", "dish", None, ["dish"], [], [], []),
    "dish:caldo_de_hongos_con_pollo": ("Caldo de hongos con pollo", "dish", None, ["dish"], [], [], []),
    "dish:caldo_de_res": ("Caldo de res", "dish", None, ["dish"], [], [], []),
    "dish:caldo_tlalpeno": ("Caldo tlalpeño", "dish", None, ["dish"], [], [], []),
    "dish:carne_asada": ("Carne asada", "dish", None, ["dish"], [], [], []),
    "dish:carne_de_cerdo_en_adobo": ("Carne de cerdo en adobo", "dish", None, ["dish"], [], [], []),
    "dish:carne_de_cerdo_en_salsa_morita": ("Carne de cerdo en salsa morita", "dish", None, ["dish"], [], [], []),
    "dish:carne_de_res_en_salsa_pasilla": ("Carne de res en salsa pasilla", "dish", None, ["dish"], [], [], []),
    "dish:cerdo_en_pasilla": ("Cerdo en pasilla", "dish", None, ["dish"], [], [], []),
    "dish:cerdo_en_salsa_verde_con_nopales": ("Cerdo en salsa verde con nopales", "dish", None, ["dish"], [], [], []),
    "dish:ceviche_de_atun": ("Ceviche de atún", "dish", None, ["dish"], [], [], []),
    "dish:ceviche_de_pescado": ("Ceviche de pescado", "dish", None, ["dish"], [], [], []),
    "dish:chayote_con_queso": ("Chayote con queso", "dish", None, ["dish"], [], [], []),
    "dish:chilaquiles_rojos_o_verdes_con_pollo": ("Chilaquiles rojos o verdes con pollo", "dish", None, ["dish"], [], [], []),
    "dish:chile_relleno_de_atun_a_la_mexicana": ("Chile relleno de atún a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:coliflor_rellena": ("Coliflor rellena", "dish", None, ["dish"], [], [], []),
    "dish:consome_de_verduras": ("Consomé de verduras", "dish", None, ["dish"], [], [], []),
    "dish:enchiladas_de_pollo": ("Enchiladas de pollo", "dish", None, ["dish"], [], [], []),
    "dish:enfrijoladas": ("Enfrijoladas", "dish", None, ["dish"], [], [], []),
    "dish:ensalada_de_atun": ("Ensalada de atún", "dish", None, ["dish", "example"], [], [], []),
    "dish:ensalada_de_huevo": ("Ensalada de huevo", "dish", None, ["dish"], [], [], []),
    "dish:espagueti_con_champinones": ("Espagueti con champiñones", "dish", None, ["dish"], [], [], []),
    "dish:estofado_de_pollo": ("Estofado de pollo", "dish", None, ["dish"], [], [], []),
    "dish:fajitas_de_pollo": ("Fajitas de pollo", "dish", None, ["dish"], [], [], []),
    "dish:fideo_seco_con_salsa_de_frijol_y_morita": ("Fideo seco con salsa de frijol y morita", "dish", None, ["dish"], [], [], []),
    "dish:flautas_de_pollo": ("Flautas de pollo", "dish", None, ["dish"], [], [], []),
    "dish:huarache_de_nopal": ("Huarache de nopal", "dish", None, ["dish"], [], [], []),
    "dish:huevo_a_la_mexicana": ("Huevo a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:huevo_con_ejotes": ("Huevo con ejotes", "dish", None, ["dish"], [], [], []),
    "dish:huevo_en_salsa_verde_con_nopales": ("Huevo en salsa verde con nopales", "dish", None, ["dish"], [], [], []),
    "dish:huevo_sobre_pan_tostado": ("Huevo sobre pan tostado", "dish", None, ["dish"], [], [], []),
    "dish:jitomates_rellenos_de_atun": ("Jitomates rellenos de atún", "dish", None, ["dish"], [], [], []),
    "dish:machaca_a_la_mexicana": ("Machaca a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:mollete": ("Mollete", "dish", None, ["dish"], [], [], []),
    "dish:nopales_asados_con_queso": ("Nopales asados con queso", "dish", None, ["dish"], [], [], []),
    "dish:omelette_de_champinones": ("Omelette de champiñones", "dish", None, ["dish"], [], [], []),
    "dish:omelette_de_ejotes": ("Omelette de ejotes", "dish", None, ["dish"], [], [], []),
    "dish:omelette_de_espinacas": ("Omelette de espinacas", "dish", None, ["dish"], [], [], []),
    "dish:omelette_de_verduras_mixtas": ("Omelette de verduras mixtas", "dish", None, ["dish"], [], [], []),
    "dish:pan_tostado_con_aguacate_y_queso": ("Pan tostado con aguacate y queso", "dish", None, ["dish"], [], [], []),
    "dish:pan_tostado_con_huevo": ("Pan tostado con huevo", "dish", None, ["dish"], [], [], []),
    "dish:pan_tostado_con_queso": ("Pan tostado con queso", "dish", None, ["dish"], [], [], []),
    "dish:pescado_a_la_plancha": ("Pescado a la plancha", "dish", None, ["dish"], [], [], []),
    "dish:pescado_empapelado_con_ensalada": ("Pescado empapelado con ensalada", "dish", None, ["dish"], [], [], []),
    "dish:picadillo_de_res": ("Picadillo de res", "dish", None, ["dish"], [], [], []),
    "dish:pollo_a_la_parrilla": ("Pollo a la parrilla", "dish", None, ["dish"], [], [], []),
    "dish:pollo_con_verdolagas": ("Pollo con verdolagas", "dish", None, ["dish"], [], [], []),
    "dish:pollo_en_salsa_verde": ("Pollo en salsa verde", "dish", None, ["dish"], [], [], []),
    "dish:pozole_de_pollo": ("Pozole de pollo", "dish", None, ["dish"], [], [], []),
    "dish:quesadilla_de_champinones": ("Quesadilla de champiñones", "dish", None, ["dish"], [], [], []),
    "dish:quesadilla_de_huitlacoche": ("Quesadilla de huitlacoche", "dish", None, ["dish"], [], [], []),
    "dish:quesadillas_con_flor_de_calabaza": ("Quesadillas con flor de calabaza", "dish", None, ["dish"], [], [], []),
    "dish:queso_panela_asado": ("Queso panela asado", "dish", None, ["dish"], [], [], []),
    "dish:rollitos_de_calabacita_con_queso": ("Rollitos de calabacita con queso", "dish", None, ["dish"], [], [], []),
    "dish:salpicon_de_queso": ("Salpicón de queso", "dish", None, ["dish"], [], [], []),
    "dish:salpicon_de_res": ("Salpicón de res", "dish", None, ["dish"], [], [], []),
    "dish:sandwich_de_queso": ("Sándwich de queso", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_alubias": ("Sopa de alubias", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_fideo_con_brocoli": ("Sopa de fideo con brócoli", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_frijol": ("Sopa de frijol", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_lentejas": ("Sopa de lentejas", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_monito_con_verduras": ("Sopa de moñito con verduras", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_pasta_con_espinacas": ("Sopa de pasta con espinacas", "dish", None, ["dish"], [], [], []),
    "dish:sopa_de_verduras": ("Sopa de verduras", "dish", None, ["dish"], [], [], []),
    "dish:sopa_estilo_oriental": ("Sopa estilo oriental", "dish", None, ["dish"], [], [], []),
    "dish:sopa_poblana": ("Sopa poblana", "dish", None, ["dish"], [], [], []),
    "dish:sopes": ("Sopes", "dish", None, ["dish"], [], [], []),
    "dish:tacos_de_carne_asada": ("Tacos de carne asada", "dish", None, ["dish"], [], [], []),
    "dish:tacos_de_huevo_a_la_mexicana": ("Tacos de huevo a la mexicana", "dish", None, ["dish"], [], [], []),
    "dish:tacos_de_queso_blanco": ("Tacos de queso blanco", "dish", None, ["dish"], [], [], []),
    "dish:tacos_dorados_de_queso": ("Tacos dorados de queso", "dish", None, ["dish"], [], [], []),
    "dish:telera_con_aguacate_y_queso": ("Telera con aguacate y queso", "dish", None, ["dish"], [], [], []),
    "dish:torta_de_huevo": ("Torta de huevo", "dish", None, ["dish"], [], [], []),
    "dish:torta_de_pollo_con_queso": ("Torta de pollo con queso", "dish", None, ["dish"], [], [], []),
    "dish:tostadas_de_picadillo_de_res": ("Tostadas de picadillo de res", "dish", None, ["dish"], [], [], []),
    "dish:tostadas_de_queso_panela": ("Tostadas de queso panela", "dish", None, ["dish"], [], [], []),
    "dish:tostadas_de_tinga_de_pollo": ("Tostadas de tinga de pollo", "dish", None, ["dish"], [], [], []),
    "dish:trucha_al_comal_con_ejotes": ("Trucha al comal con ejotes", "dish", None, ["dish"], [], [], []),

    # --- preparations ---
    "prep:alubias_caldosas": ("Alubias caldosas", "preparation", "legume", ["preparation", "garnish"], ["menu_side"], [], ["ing:alubia"]),
    "prep:arroz_blanco": ("Arroz blanco", "preparation", "cereal", ["preparation", "garnish"], ["menu_side"], [], ["ing:arroz"]),
    "prep:arroz_rojo": ("Arroz rojo", "preparation", "cereal", ["preparation", "garnish"], ["menu_side"], [], ["ing:arroz"]),
    "prep:caldo_de_pollo": ("Caldo de pollo", "preparation", "animal_protein", ["preparation", "ingredient"], [], [], ["ing:pollo"]),
    "prep:ensalada_de_nopales": ("Ensalada de nopales", "preparation", "vegetable", ["preparation", "garnish"], ["menu_side"], [], ["ing:nopal"]),
    "prep:ensalada_de_verduras_mixtas": ("Ensalada de verduras mixtas", "preparation", "vegetable", ["preparation", "garnish"], ["explicit_garnish_label"], [], ["ing:lechuga", "ing:jitomate", "ing:cebolla", "ing:zanahoria"]),
    "prep:frijoles_caldosos": ("Frijoles caldosos", "preparation", "legume", ["preparation", "garnish"], ["menu_side"], [], ["ing:frijol"]),
    "prep:frijoles_cocidos": ("Frijoles cocidos", "preparation", "legume", ["preparation", "garnish"], ["menu_side"], [], ["ing:frijol"]),
    "prep:frijoles_de_la_olla": ("Frijoles de la olla", "preparation", "legume", ["preparation", "garnish"], ["menu_side", "example"], [], ["ing:frijol"]),
    "prep:frijoles_machacados": ("Frijoles machacados", "preparation", "legume", ["preparation", "garnish"], ["menu_side"], [], ["ing:frijol"]),
    "prep:guacamole": ("Guacamole", "preparation", "fat", ["preparation", "garnish", "ingredient"], ["menu_side"], [], ["ing:aguacate"]),
    "prep:pico_de_gallo": ("Pico de gallo", "preparation", "vegetable", ["preparation", "garnish", "ingredient"], ["menu_side"], [], ["ing:jitomate", "ing:cebolla"]),
    "prep:salsa": ("Salsa", "preparation", "condiment", ["preparation", "condiment"], [], [], []),
    "prep:salsa_de_chiles_guajillo_y_ancho": ("Salsa de chiles guajillo y ancho", "preparation", "condiment", ["preparation", "condiment"], [], [], ["ing:chile_guajillo", "ing:cebolla", "ing:ajo", "ing:especias"]),
    "prep:salsa_de_jitomate_natural": ("Salsa de jitomate natural", "preparation", "condiment", ["preparation", "condiment"], [], [], ["ing:jitomate"]),
    "prep:salsa_de_pasilla": ("Salsa de pasilla", "preparation", "condiment", ["preparation", "condiment"], [], [], []),
    "prep:salsa_mexicana": ("Salsa mexicana", "preparation", "condiment", ["preparation", "condiment"], [], [], []),
    "prep:salsa_morita": ("Salsa morita", "preparation", "condiment", ["preparation", "condiment"], [], [], ["ing:chile_morita"]),
    "prep:salsa_roja": ("Salsa roja", "preparation", "condiment", ["preparation", "condiment"], [], [], []),
    "prep:salsa_verde": ("Salsa verde", "preparation", "condiment", ["preparation", "condiment"], [], [], []),
    "prep:salsa_verde_o_roja": ("Salsa verde o roja", "preparation", "condiment", ["preparation", "condiment"], ["alternative"], [], ["prep:salsa_verde", "prep:salsa_roja"]),

    # --- ingredients: vegetables ---
    "ing:acelga": ("Acelga", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["acelgas"], []),
    "ing:apio": ("Apio", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:brocoli": ("Brócoli", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:calabacita": ("Calabacita", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:calabaza": ("Calabaza", "ingredient", "vegetable", ["ingredient"], ["mixture_component"], [], []),
    "ing:cebolla": ("Cebolla", "ingredient", "vegetable", ["ingredient"], [], [], []),
    "ing:cebollita_cambray": ("Cebollita cambray", "ingredient", "vegetable", ["ingredient"], ["mixture_component"], [], []),
    "ing:champinon": ("Champiñón", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["champinones"], []),
    "ing:chayote": ("Chayote", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:chicharo": ("Chícharo", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["chicharos"], []),
    "ing:chile_poblano": ("Chile poblano", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:col": ("Col", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:coliflor": ("Coliflor", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:ejote": ("Ejote", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:espinaca": ("Espinaca", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["espinacas"], []),
    "ing:flor_de_calabaza": ("Flor de calabaza", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:germen_de_alfalfa": ("Germen de alfalfa", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:huitlacoche": ("Huitlacoche", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:jicama": ("Jícama", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:jitomate": ("Jitomate", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:lechuga": ("Lechuga", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["lechugas"], []),
    "ing:nopal": ("Nopal", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["nopales"], []),
    "ing:pepino": ("Pepino", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:pimiento": ("Pimiento", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:rabano": ("Rábano", "ingredient", "vegetable", ["ingredient"], ["mixture_component"], [], []),
    "ing:seta": ("Seta", "ingredient", "vegetable", ["ingredient", "exchange_item"], ["synonym_hongo_seta"], ["hongos o setas"], []),
    "ing:verdura": ("Verdura", "ingredient", "vegetable", ["ingredient"], ["generic"], [], []),
    "ing:verdolaga": ("Verdolaga", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], ["verdolagas"], []),
    "ing:verduras_mixtas": ("Verduras mixtas", "ingredient", "vegetable", ["ingredient", "garnish"], ["variable_composition"], [], []),
    "ing:zanahoria": ("Zanahoria", "ingredient", "vegetable", ["ingredient", "exchange_item"], [], [], []),
    "ing:maiz_pozolero": ("Maíz pozolero", "ingredient", "cereal", ["ingredient"], [], [], []),

    # --- ingredients: fruits ---
    "ing:arandano_seco": ("Arándano seco", "ingredient", "fruit", ["ingredient", "exchange_item"], [], ["arandanos secos"], []),
    "ing:chabacano": ("Chabacano", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:chicozapote": ("Chicozapote", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:ciruela": ("Ciruela", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:durazno_amarillo": ("Durazno amarillo", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:fresa": ("Fresa", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:granada_roja": ("Granada roja", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:guayaba": ("Guayaba", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:higo": ("Higo", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:kiwi": ("Kiwi", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:mamey": ("Mamey", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:mandarina": ("Mandarina", "ingredient", "fruit", ["ingredient", "exchange_item"], ["alias_tangerina"], ["tangerina"], []),
    "ing:mango": ("Mango", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:manzana": ("Manzana", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:melon": ("Melón", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:naranja": ("Naranja", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:papaya": ("Papaya", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:pasa": ("Pasas", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:pera": ("Pera", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:pina": ("Piña", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:platano": ("Plátano", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:platano_dominico": ("Plátano dominico", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:platano_tabasco": ("Plátano tabasco", "ingredient", "fruit", ["ingredient"], [], [], []),
    "ing:sandia": ("Sandía", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:toronja": ("Toronja", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:tuna": ("Tuna", "ingredient", "fruit", ["ingredient", "exchange_item"], [], [], []),
    "ing:uva": ("Uva", "ingredient", "fruit", ["ingredient", "exchange_item"], [], ["uvas"], []),

    # --- ingredients: cereals and tubers ---
    "ing:amaranto_tostado": ("Amaranto tostado", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:arroz": ("Arroz", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:avena": ("Avena", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:bolillo_sin_migajon": ("Bolillo sin migajón", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:bollo_de_hamburguesa": ("Bollo de hamburguesa", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:camote": ("Camote", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:centeno": ("Centeno", "ingredient", "cereal", ["ingredient"], ["mentioned_only"], [], []),
    "ing:cereal_de_caja_sin_azucar": ("Cereal de caja sin azúcar", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:elote": ("Elote", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:espagueti": ("Espagueti", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:galleta_habanera": ("Galleta habanera", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:galleta_maria": ("Galleta maría", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:galletas_de_maiz_horneadas_sin_grasa": ("Galletas de maíz horneadas sin grasa", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:granola_baja_en_grasa": ("Granola baja en grasa", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:maiz": ("Maíz", "ingredient", "cereal", ["ingredient"], ["mentioned_only"], [], []),
    "ing:palomitas_de_maiz_sin_grasa": ("Palomitas de maíz sin grasa", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:pan_de_caja": ("Pan de caja", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:pan_tostado": ("Pan tostado", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:papa": ("Papa", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:pasta": ("Pasta", "ingredient", "cereal", ["ingredient", "exchange_item"], ["spelling_monito"], [], []),
    "ing:salvado_de_trigo": ("Salvado de trigo", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:sope_de_maiz": ("Sope de maíz", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:telera_sin_migajon": ("Telera sin migajón", "ingredient", "cereal", ["ingredient", "exchange_item"], [], [], []),
    "ing:tortilla_de_maiz": ("Tortilla de maíz", "ingredient", "cereal", ["ingredient", "exchange_item", "garnish"], ["menu_side"], [], []),
    "ing:tostada_de_maiz_horneada": ("Tostada de maíz horneada", "ingredient", "cereal", ["ingredient", "exchange_item", "garnish"], ["menu_side"], [], []),
    "ing:trigo": ("Trigo", "ingredient", "cereal", ["ingredient"], ["mentioned_only"], [], []),
    "ing:yuca": ("Yuca", "ingredient", "cereal", ["ingredient"], ["mentioned_only"], [], []),

    # --- ingredients: legumes ---
    "ing:alubia": ("Alubia", "ingredient", "legume", ["ingredient", "exchange_item"], [], [], []),
    "ing:alverjon": ("Alverjón", "ingredient", "legume", ["ingredient", "exchange_item"], [], [], []),
    "ing:frijol": ("Frijol", "ingredient", "legume", ["ingredient", "exchange_item"], [], ["frijoles"], []),
    "ing:garbanzo": ("Garbanzo", "ingredient", "legume", ["ingredient", "exchange_item"], [], ["garbanzos"], []),
    "ing:haba": ("Haba", "ingredient", "legume", ["ingredient", "exchange_item"], [], [], []),
    "ing:lenteja": ("Lenteja", "ingredient", "legume", ["ingredient", "exchange_item"], [], [], []),

    # --- ingredients: animal protein, dairy, eggs ---
    "ing:atun": ("Atún", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:bistec_de_res_o_cerdo": ("Bistec de res o cerdo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], ["alternative_protein"], [], ["ing:carne_de_res", "ing:carne_de_cerdo"]),
    "ing:carne_de_cerdo": ("Carne de cerdo", "ingredient", "animal_protein", ["ingredient"], [], ["cerdo"], []),
    "ing:carne_de_pollo_res_o_cerdo": ("Carne de pollo, res o cerdo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], ["alternative_protein"], [], ["ing:pollo", "ing:carne_de_res", "ing:carne_de_cerdo"]),
    "ing:carne_de_res": ("Carne de res", "ingredient", "animal_protein", ["ingredient"], [], ["res"], []),
    "ing:carne_molida_pulpa_res_o_cerdo": ("Carne molida de pulpa de res o cerdo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], ["alternative_protein"], [], ["ing:carne_de_res", "ing:carne_de_cerdo"]),
    "ing:charales_frescos": ("Charales frescos", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:clara_de_huevo": ("Clara de huevo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], ["claras de huevo"], []),
    "ing:huevo": ("Huevo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], ["huevos"], []),
    "ing:jamon_de_pavo": ("Jamón de pavo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:jocoque": ("Jocoque", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),
    "ing:leche": ("Leche", "ingredient", "dairy", ["ingredient"], ["generic"], [], []),
    "ing:leche_descremada": ("Leche descremada", "ingredient", "dairy", ["ingredient", "beverage", "exchange_item"], [], [], []),
    "ing:pavo": ("Pavo", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:pescado": ("Pescado", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:pollo": ("Pollo", "ingredient", "animal_protein", ["ingredient"], ["aves"], [], []),
    "ing:queso": ("Queso", "ingredient", "dairy", ["ingredient"], ["generic"], [], []),
    "ing:queso_blanco": ("Queso blanco", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),
    "ing:queso_cottage_o_requeson": ("Queso cottage o requesón", "ingredient", "dairy", ["ingredient", "exchange_item"], ["alternative_dairy"], [], []),
    "ing:queso_oaxaca": ("Queso oaxaca", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),
    "ing:queso_panela": ("Queso panela", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),
    "ing:sardina": ("Sardina", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:trucha": ("Trucha", "ingredient", "animal_protein", ["ingredient", "exchange_item"], [], [], []),
    "ing:yogur": ("Yogur", "ingredient", "dairy", ["ingredient"], ["generic"], [], []),
    "ing:yogur_descremado": ("Yogur descremado", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),
    "ing:yogur_natural_sin_azucar": ("Yogur natural sin azúcar", "ingredient", "dairy", ["ingredient", "exchange_item"], [], [], []),

    # --- ingredients: fats and seeds ---
    "ing:aceite": ("Aceite", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:aceite_de_oliva": ("Aceite de oliva", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:aceituna": ("Aceituna", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:aguacate": ("Aguacate", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:ajonjoli": ("Ajonjolí", "ingredient", "fat", ["ingredient"], ["mentioned_only"], [], []),
    "ing:almendra": ("Almendra", "ingredient", "fat", ["ingredient", "exchange_item"], [], ["almendras"], []),
    "ing:cacahuate": ("Cacahuate", "ingredient", "fat", ["ingredient", "exchange_item"], [], ["cacahuates"], []),
    "ing:nuez": ("Nuez", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:semilla_de_calabaza": ("Semillas de calabaza", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:semilla_de_girasol": ("Semilla de girasol", "ingredient", "fat", ["ingredient", "exchange_item"], [], [], []),
    "ing:mayonesa": ("Mayonesa", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:mantequilla": ("Mantequilla", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:manteca": ("Manteca", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:crema": ("Crema", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:margarina": ("Margarina", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:tocino": ("Tocino", "ingredient", "fat", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:aderezos": ("Aderezos", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:frituras": ("Frituras", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:empanizados": ("Empanizados", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:capeados": ("Capeados", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),

    # --- condiments and miscellaneous ingredients ---
    "ing:ajo": ("Ajo", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:chile_de_arbol": ("Chile de árbol", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:chile_guajillo": ("Chile guajillo", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:chile_morita": ("Chile morita", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:cilantro": ("Cilantro", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:epazote": ("Epazote", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:especias": ("Especias", "ingredient", "condiment", ["ingredient"], ["generic"], [], []),
    "ing:hierbas_aromaticas": ("Hierbas aromáticas", "ingredient", "condiment", ["ingredient"], ["recommendation"], [], []),
    "ing:jugo_de_limon": ("Jugo de limón", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:limon": ("Limón", "ingredient", "condiment", ["ingredient", "exchange_item"], ["fruit_condiment"], [], []),
    "ing:oregano": ("Orégano", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:pimienta": ("Pimienta", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:sal": ("Sal", "ingredient", "condiment", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:salsa_inglesa": ("Salsa inglesa", "ingredient", "condiment", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:vinagre": ("Vinagre", "ingredient", "condiment", ["ingredient"], [], [], []),
    "ing:concentrado_de_consome": ("Concentrado de consomé", "ingredient", "condiment", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:azucar": ("Azúcar", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:edulcorantes": ("Edulcorantes", "ingredient", "other", ["ingredient"], ["warning_mention"], [], []),
    "ing:miel": ("Miel", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:piloncillo": ("Piloncillo", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:mermelada": ("Mermelada", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:cajeta": ("Cajeta", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:pasteles": ("Pasteles", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:galletas": ("Galletas", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:pan_dulce": ("Pan dulce", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:postres": ("Postres", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:dulces": ("Dulces", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:chantilly": ("Chantilly", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:cecina": ("Cecina", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:embutidos": ("Embutidos", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:alimentos_industrializados": ("Alimentos industrializados", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),
    "ing:productos_ultraprocesados": ("Productos ultraprocesados", "ingredient", "other", ["ingredient"], ["avoid_recommendation"], [], []),

    # --- documented mixtures (shared quantity; individual amounts not invented) ---
    "ing:mezcla_jitomate_cebolla": ("Jitomate y cebolla", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:jitomate", "ing:cebolla"]),
    "ing:mezcla_jitomate_cebolla_chile_serrano": ("Jitomate, cebolla y chile serrano", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:jitomate", "ing:cebolla"]),
    "ing:mezcla_jitomate_cebolla_chile_morita": ("Jitomate, cebolla y chile morita", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:jitomate", "ing:cebolla", "ing:chile_morita"]),
    "ing:mezcla_jitomate_chile_guajillo_epazote_cebolla_ajo_especias": ("Jitomate, chile guajillo, epazote, cebolla, ajo y especias", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:jitomate", "ing:chile_guajillo", "ing:epazote", "ing:cebolla", "ing:ajo", "ing:especias"]),
    "ing:mezcla_cebolla_ajo_especias": ("Cebolla, ajo y especias", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:cebolla", "ing:ajo", "ing:especias"]),
    "ing:mezcla_ajo_especias": ("Ajo y especias", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:ajo", "ing:especias"]),
    "ing:mezcla_ajo_chile_arbol_especias": ("Ajo, chile de árbol y especias", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:ajo", "ing:chile_de_arbol", "ing:especias"]),
    "ing:mezcla_pimiento_cebolla": ("Pimiento rojo y cebolla", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:pimiento", "ing:cebolla"]),
    "ing:mezcla_zanahoria_chicharo": ("Zanahoria y chícharos", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:zanahoria", "ing:chicharo"]),
    "ing:mezcla_champinon_cebollita_cambray": ("Champiñones y cebollitas cambray", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:champinon", "ing:cebollita_cambray"]),
    "ing:mezcla_calabacita_zanahoria": ("Calabacita y zanahoria", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:calabacita", "ing:zanahoria"]),
    "ing:mezcla_lechuga_rabano": ("Lechuga y rábano", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:lechuga", "ing:rabano"]),
    "ing:mezcla_zanahoria_calabacita_chayote": ("Zanahoria, calabacita y chayote", "ingredient", "mixture", ["ingredient", "mixture"], ["shared_quantity"], [], ["ing:zanahoria", "ing:calabacita", "ing:chayote"]),
    "ing:mezcla_limon_oregano_ajo_sal_pimienta_vinagre": ("Limón, orégano, ajo, sal, pimienta y vinagre", "ingredient", "mixture", ["ingredient", "mixture", "condiment"], ["shared_quantity"], [], ["ing:limon", "ing:oregano", "ing:ajo", "ing:sal", "ing:pimienta", "ing:vinagre"]),

    # --- beverages ---
    "bev:agua_simple": ("Agua simple", "beverage", "beverage", ["beverage"], ["recommended"], [], []),
    "bev:agua_mineral": ("Agua mineral", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:bebidas_azucaradas": ("Bebidas azucaradas", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:bebidas_con_cafeina": ("Bebidas con cafeína", "beverage", "beverage", ["beverage"], ["warning_mention"], [], []),
    "bev:bebidas_energizantes": ("Bebidas energizantes", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:bebidas_hidratantes": ("Bebidas hidratantes", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:bebidas_no_alcoholicas": ("Bebidas no alcohólicas", "beverage", "beverage", ["beverage"], ["warning_label_context"], [], []),
    "bev:bebidas_ultraprocesadas": ("Bebidas ultraprocesadas", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:jugos": ("Jugos", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:nectares": ("Néctares", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:refrescos": ("Refrescos", "beverage", "beverage", ["beverage"], ["avoid_recommendation"], [], []),
    "bev:te_sin_azucar": ("Té sin azúcar", "beverage", "beverage", ["beverage", "menu_item"], [], [], []),
}

# Raw dish titles -> canonical entity id. Duplicates/variants are grouped here.
DISH_MAP = {
    "Alambre de pollo": "dish:alambre_de_pollo",
    "Alambre de res": "dish:alambre_de_res",
    "Albóndigas de pollo": "dish:albondigas_de_pollo",
    "Arroz con verdura": "dish:arroz_con_verdura",
    "Avena": "dish:avena",
    "Bistec de res a la mexicana": "dish:bistec_de_res_a_la_mexicana",
    "Bistec encebollado": "dish:bistec_encebollado",
    "Calabacitas a la mexicana": "dish:calabacitas_a_la_mexicana",
    "Calabazas rellenas de queso": "dish:calabazas_rellenas_de_queso",
    "Caldo de haba": "dish:caldo_de_haba",
    "Caldo de hongos con pollo": "dish:caldo_de_hongos_con_pollo",
    "Caldo de res": "dish:caldo_de_res",
    "Caldo tlalpeño": "dish:caldo_tlalpeno",
    "Carne asada": "dish:carne_asada",
    "Carne de cerdo en adobo": "dish:carne_de_cerdo_en_adobo",
    "Carne de cerdo en salsa morita": "dish:carne_de_cerdo_en_salsa_morita",
    "Carne de res en salsa pasilla": "dish:carne_de_res_en_salsa_pasilla",
    "Cerdo en pasilla": "dish:cerdo_en_pasilla",
    "Cerdo en salsa verde con nopales": "dish:cerdo_en_salsa_verde_con_nopales",
    "Ceviche de atún": "dish:ceviche_de_atun",
    "Ceviche de pescado": "dish:ceviche_de_pescado",
    "Chayote con queso": "dish:chayote_con_queso",
    "Chayotes al horno con queso": "dish:chayote_con_queso",
    "Chilaquiles rojos o verdes con pollo": "dish:chilaquiles_rojos_o_verdes_con_pollo",
    "Chile relleno de atún a la mexicana": "dish:chile_relleno_de_atun_a_la_mexicana",
    "Coliflor rellena": "dish:coliflor_rellena",
    "Consomé de verduras": "dish:consome_de_verduras",
    "Enchiladas de pollo": "dish:enchiladas_de_pollo",
    "Enfrijoladas": "dish:enfrijoladas",
    "Ensalada de huevo": "dish:ensalada_de_huevo",
    "Ensalada de verduras mixtas": "prep:ensalada_de_verduras_mixtas",
    "Espagueti con champiñones": "dish:espagueti_con_champinones",
    "Estofado de pollo": "dish:estofado_de_pollo",
    "Fajitas de pollo": "dish:fajitas_de_pollo",
    "Fideo seco con salsa de frijol y morita": "dish:fideo_seco_con_salsa_de_frijol_y_morita",
    "Flautas de pollo": "dish:flautas_de_pollo",
    "Huarache de nopal": "dish:huarache_de_nopal",
    "Huevo a la mexicana": "dish:huevo_a_la_mexicana",
    "Huevos a la mexicana": "dish:huevo_a_la_mexicana",
    "Huevo con ejotes": "dish:huevo_con_ejotes",
    "Huevo en salsa verde con nopales": "dish:huevo_en_salsa_verde_con_nopales",
    "Huevos ahogados en salsa verde con nopales": "dish:huevo_en_salsa_verde_con_nopales",
    "Huevo sobre pan tostado": "dish:huevo_sobre_pan_tostado",
    "Jitomates rellenos de atún": "dish:jitomates_rellenos_de_atun",
    "Machaca a la mexicana": "dish:machaca_a_la_mexicana",
    "Mollete": "dish:mollete",
    "Nopales asados con queso": "dish:nopales_asados_con_queso",
    "Omelette de champiñones": "dish:omelette_de_champinones",
    "Omelette de ejotes": "dish:omelette_de_ejotes",
    "Omelette de espinaca": "dish:omelette_de_espinacas",
    "Omelette de espinacas": "dish:omelette_de_espinacas",
    "Omelette de verduras mixtas": "dish:omelette_de_verduras_mixtas",
    "Pan tostado con aguacate y queso": "dish:pan_tostado_con_aguacate_y_queso",
    "Pan tostado con huevo": "dish:pan_tostado_con_huevo",
    "Pan tostado con queso": "dish:pan_tostado_con_queso",
    "Pescado a la plancha": "dish:pescado_a_la_plancha",
    "Pescado empapelado con ensalada": "dish:pescado_empapelado_con_ensalada",
    "Picadillo de res": "dish:picadillo_de_res",
    "Pollo a la parrilla": "dish:pollo_a_la_parrilla",
    "Pollo con verdolagas": "dish:pollo_con_verdolagas",
    "Pollo en salsa verde": "dish:pollo_en_salsa_verde",
    "Pozole de pollo": "dish:pozole_de_pollo",
    "Quesadilla de champiñones": "dish:quesadilla_de_champinones",
    "Quesadillas de champiñones": "dish:quesadilla_de_champinones",
    "Quesadilla de huitlacoche": "dish:quesadilla_de_huitlacoche",
    "Quesadillas con flor de calabaza": "dish:quesadillas_con_flor_de_calabaza",
    "Queso panela asado": "dish:queso_panela_asado",
    "Rollitos de calabacita con queso": "dish:rollitos_de_calabacita_con_queso",
    "Salpicón de queso": "dish:salpicon_de_queso",
    "Salpicón de res": "dish:salpicon_de_res",
    "Sándwich de queso": "dish:sandwich_de_queso",
    "Sándwich de queso blanco": "dish:sandwich_de_queso",
    "Sopa de alubias": "dish:sopa_de_alubias",
    "Sopa de fideo con brócoli": "dish:sopa_de_fideo_con_brocoli",
    "Sopa de frijol": "dish:sopa_de_frijol",
    "Sopa de lentejas": "dish:sopa_de_lentejas",
    "Sopa de moñito con verduras": "dish:sopa_de_monito_con_verduras",
    "Sopa de pasta con espinacas": "dish:sopa_de_pasta_con_espinacas",
    "Sopa de verduras": "dish:sopa_de_verduras",
    "Sopa estilo oriental": "dish:sopa_estilo_oriental",
    "Sopa poblana": "dish:sopa_poblana",
    "Sopes": "dish:sopes",
    "Sopes de pollo": "dish:sopes",
    "Tacos de carne asada": "dish:tacos_de_carne_asada",
    "Tacos de huevo a la mexicana": "dish:tacos_de_huevo_a_la_mexicana",
    "Tacos de queso blanco": "dish:tacos_de_queso_blanco",
    "Tacos dorados de queso": "dish:tacos_dorados_de_queso",
    "Telera con aguacate y queso": "dish:telera_con_aguacate_y_queso",
    "Torta de huevo": "dish:torta_de_huevo",
    "Torta de pollo con queso": "dish:torta_de_pollo_con_queso",
    "Tostadas de picadillo de res": "dish:tostadas_de_picadillo_de_res",
    "Tostadas de queso panela": "dish:tostadas_de_queso_panela",
    "Tostadas de tinga de pollo": "dish:tostadas_de_tinga_de_pollo",
    "Trucha al comal con ejotes": "dish:trucha_al_comal_con_ejotes",
    "Bistec en salsa verde": "dish:bistec_en_salsa_verde",
    "Ensalada de atún": "dish:ensalada_de_atun",
}

# Exact labels for compound/alternative items and documented mixtures.
# value: (entity_id, form, components, related_entities)
SPECIAL_LABEL_MAP = {
    "bistec de res o cerdo": ("ing:bistec_de_res_o_cerdo", None, ["ing:carne_de_res", "ing:carne_de_cerdo"], []),
    "carne de pollo res o cerdo": ("ing:carne_de_pollo_res_o_cerdo", None, ["ing:pollo", "ing:carne_de_res", "ing:carne_de_cerdo"], []),
    "carne molida de pulpa de res o cerdo": ("ing:carne_molida_pulpa_res_o_cerdo", None, ["ing:carne_de_res", "ing:carne_de_cerdo"], []),
    "queso cottage o requeson": ("ing:queso_cottage_o_requeson", None, [], []),
    "jitomate y cebolla": ("ing:mezcla_jitomate_cebolla", "generica", ["ing:jitomate", "ing:cebolla"], []),
    "jitomate y cebolla picada": ("ing:mezcla_jitomate_cebolla", "picada", ["ing:jitomate", "ing:cebolla"], []),
    "jitomate y cebolla al gusto": ("ing:mezcla_jitomate_cebolla", "al_gusto", ["ing:jitomate", "ing:cebolla"], []),
    "cebolla y jitomate al gusto": ("ing:mezcla_jitomate_cebolla", "al_gusto", ["ing:jitomate", "ing:cebolla"], []),
    "cebolla y jitomate": ("ing:mezcla_jitomate_cebolla", "generica", ["ing:jitomate", "ing:cebolla"], []),
    "jitomate cebolla y chile serrano": ("ing:mezcla_jitomate_cebolla_chile_serrano", "generica", ["ing:jitomate", "ing:cebolla", "ing:chile_serrano"], []),
    "jitomate cebolla y chile morita al gusto": ("ing:mezcla_jitomate_cebolla_chile_morita", "al_gusto", ["ing:jitomate", "ing:cebolla", "ing:chile_morita"], []),
    "jitomate chile guajillo epazote cebolla ajo y especias al gusto": ("ing:mezcla_jitomate_chile_guajillo_epazote_cebolla_ajo_especias", "al_gusto", ["ing:jitomate", "ing:chile_guajillo", "ing:epazote", "ing:cebolla", "ing:ajo", "ing:especias"], []),
    "cebolla ajo y especias al gusto": ("ing:mezcla_cebolla_ajo_especias", "al_gusto", ["ing:cebolla", "ing:ajo", "ing:especias"], []),
    "ajo y especias al gusto": ("ing:mezcla_ajo_especias", "al_gusto", ["ing:ajo", "ing:especias"], []),
    "ajo chile de arbol y especias al gusto": ("ing:mezcla_ajo_chile_arbol_especias", "al_gusto", ["ing:ajo", "ing:chile_de_arbol", "ing:especias"], []),
    "pimiento rojo y cebolla": ("ing:mezcla_pimiento_cebolla", "generica", ["ing:pimiento", "ing:cebolla"], []),
    "zanahoria y chicharos": ("ing:mezcla_zanahoria_chicharo", "generica", ["ing:zanahoria", "ing:chicharo"], []),
    "champinones y cebollitas cambray": ("ing:mezcla_champinon_cebollita_cambray", "generica", ["ing:champinon", "ing:cebollita_cambray"], []),
    "calabacita y zanahoria hervidas": ("ing:mezcla_calabacita_zanahoria", "hervidas", ["ing:calabacita", "ing:zanahoria"], []),
    "lechuga y rabano": ("ing:mezcla_lechuga_rabano", "generica", ["ing:lechuga", "ing:rabano"], []),
    "zanahoria calabacita y chayote": ("ing:mezcla_zanahoria_calabacita_chayote", "generica", ["ing:zanahoria", "ing:calabacita", "ing:chayote"], []),
    "limon oregano ajo sal pimienta y vinagre al gusto": ("ing:mezcla_limon_oregano_ajo_sal_pimienta_vinagre", "al_gusto", ["ing:limon", "ing:oregano", "ing:ajo", "ing:sal", "ing:pimienta", "ing:vinagre"], []),
    "verduras mixtas": ("ing:verduras_mixtas", "generica", [], []),
    "verduras mixtas zanahoria chayote pimiento cebolla jitomate y calabaza": ("ing:verduras_mixtas", "componentes_explicitos", ["ing:zanahoria", "ing:chayote", "ing:pimiento", "ing:cebolla", "ing:jitomate", "ing:calabaza"], []),
    "verduras pimientos y cebolla": ("ing:verduras_mixtas", "componentes_explicitos", ["ing:pimiento", "ing:cebolla"], []),
    "verduras lechuga jitomate y cebolla": ("ing:verduras_mixtas", "componentes_explicitos", ["ing:lechuga", "ing:jitomate", "ing:cebolla"], []),
    "verdura jitomate y nopales": ("ing:verduras_mixtas", "componentes_explicitos", ["ing:jitomate", "ing:nopal"], []),
    "verdura lechuga jitomate y cebolla": ("ing:verduras_mixtas", "componentes_explicitos", ["ing:lechuga", "ing:jitomate", "ing:cebolla"], []),
    "verdura hervida": ("ing:verdura", "hervida", [], []),
    "salsa verde o roja al gusto": ("prep:salsa_verde_o_roja", "alternativa", ["prep:salsa_verde", "prep:salsa_roja"], []),
    "salsa verde al gusto": ("prep:salsa_verde", "al_gusto", [], []),
    "salsa roja al gusto": ("prep:salsa_roja", "al_gusto", [], []),
    "salsa al gusto": ("prep:salsa", "al_gusto", [], []),
    "salsa morita con especias al gusto": ("prep:salsa_morita", "con_especias", [], []),
    "salsa de pasilla al gusto": ("prep:salsa_de_pasilla", "al_gusto", [], []),
    "salsa pasilla al gusto": ("prep:salsa_de_pasilla", "al_gusto", [], []),
    "salsa de chiles guajillo y ancho con especias al gusto": ("prep:salsa_de_chiles_guajillo_y_ancho", "con_especias", ["ing:chile_guajillo", "ing:cebolla", "ing:ajo", "ing:especias"], []),
    "salsa de jitomate natural": ("prep:salsa_de_jitomate_natural", "generica", ["ing:jitomate"], []),
    "salsa mexicana al gusto": ("prep:salsa_mexicana", "al_gusto", [], []),
    "pico de gallo": ("prep:pico_de_gallo", "generica", ["ing:jitomate", "ing:cebolla"], []),
    "guacamole": ("prep:guacamole", "generica", ["ing:aguacate"], []),
    "caldo de pollo al gusto": ("prep:caldo_de_pollo", "al_gusto", ["ing:pollo"], []),
    "caldo de pollo sin grasa": ("prep:caldo_de_pollo", "sin_grasa", ["ing:pollo"], []),
    "ensalada de nopales": ("prep:ensalada_de_nopales", "generica", ["ing:nopal"], []),
    "ensalada mixta de verduras": ("prep:ensalada_de_verduras_mixtas", "mixta", ["ing:lechuga", "ing:jitomate", "ing:cebolla"], []),
    "frijoles caldosos": ("prep:frijoles_caldosos", "generica", ["ing:frijol"], []),
    "frijoles cocidos": ("prep:frijoles_cocidos", "generica", ["ing:frijol"], []),
    "frijol cocido": ("prep:frijoles_cocidos", "generica", ["ing:frijol"], []),
    "frijoles machacados": ("prep:frijoles_machacados", "generica", ["ing:frijol"], []),
    "frijol machacado": ("prep:frijoles_machacados", "generica", ["ing:frijol"], []),
    "frijoles de la olla": ("prep:frijoles_de_la_olla", "generica", ["ing:frijol"], []),
    "alubias caldosas": ("prep:alubias_caldosas", "generica", ["ing:alubia"], []),
    "arroz blanco": ("prep:arroz_blanco", "generica", ["ing:arroz"], []),
    "arroz rojo": ("prep:arroz_rojo", "generica", ["ing:arroz"], []),
    "carne de res": ("ing:carne_de_res", "generica", [], []),
    "bistec": ("ing:carne_de_res", "bistec", [], []),
    "bistec de res": ("ing:carne_de_res", "bistec", [], []),
    "carne de res maciza": ("ing:carne_de_res", "maciza", [], []),
    "maciza de res": ("ing:carne_de_res", "maciza", [], []),
    "pulpa de res molida": ("ing:carne_de_res", "pulpa_molida", [], []),
    "machaca de res": ("ing:carne_de_res", "machaca", [], []),
    "carne de res cocida y deshebrada": ("ing:carne_de_res", "cocida_deshebrada", [], []),
    "carne de cerdo magra": ("ing:carne_de_cerdo", "magra", [], []),
    "maciza de cerdo": ("ing:carne_de_cerdo", "maciza", [], []),
    "chuleta de cerdo no ahumada": ("ing:carne_de_cerdo", "chuleta_no_ahumada", [], []),
    "pechuga de pollo deshebrada": ("ing:pollo", "pechuga_deshebrada", [], []),
    "pechuga de pollo molida": ("ing:pollo", "pechuga_molida", [], []),
    "fajitas de pechuga de pollo": ("ing:pollo", "fajitas_pechuga", [], []),
    "pechuga de pollo sin piel": ("ing:pollo", "pechuga_sin_piel", [], []),
    "pollo deshebrado": ("ing:pollo", "deshebrado", [], []),
    "pieza de pollo sin piel": ("ing:pollo", "pieza_sin_piel", [], []),
    "pierna o muslo sin piel": ("ing:pollo", "pierna_o_muslo_sin_piel", [], []),
    "pollo": ("ing:pollo", "generica", [], []),
    "claras de huevo": ("ing:clara_de_huevo", "generica", [], []),
    "clara de huevo": ("ing:clara_de_huevo", "generica", [], []),
    "huevo duro picado": ("ing:huevo", "duro_picado", [], []),
    "huevo": ("ing:huevo", "generico", [], []),
    "atun": ("ing:atun", "generico", [], []),
    "atun en agua": ("ing:atun", "en_agua", [], []),
    "atun en lata": ("ing:atun", "en_lata", [], []),
    "atun fresco": ("ing:atun", "fresco", [], []),
    "filete de pescado": ("ing:pescado", "filete", [], []),
    "pescado": ("ing:pescado", "generico", [], []),
    "sardina en tomate": ("ing:sardina", "en_tomate", [], []),
    "trucha fresca": ("ing:trucha", "fresca", [], []),
    "trucha": ("ing:trucha", "generica", [], []),
    "queso panela en cuadritos": ("ing:queso_panela", "cuadritos", [], []),
    "queso panela rallado": ("ing:queso_panela", "rallado", [], []),
    "queso panela": ("ing:queso_panela", "generica", [], []),
    "queso blanco": ("ing:queso_blanco", "generica", [], []),
    "queso oaxaca": ("ing:queso_oaxaca", "generica", [], []),
    "leche descremada": ("ing:leche_descremada", "generica", [], []),
    "yogur descremado": ("ing:yogur_descremado", "generica", [], []),
    "yogur natural sin azucar": ("ing:yogur_natural_sin_azucar", "generica", [], []),
    "leche": ("ing:leche", "generica", [], []),
    "yogur": ("ing:yogur", "generica", [], []),
    "queso": ("ing:queso", "generico", [], []),
    "pan tostado integral": ("ing:pan_tostado", "integral", [], []),
    "pan tostado": ("ing:pan_tostado", "generica", [], []),
    "pan de caja": ("ing:pan_de_caja", "generica", [], []),
    "telera sin migajon": ("ing:telera_sin_migajon", "generica", [], []),
    "tortilla de maiz horneada": ("ing:tortilla_de_maiz", "horneada", [], []),
    "tortilla de maiz": ("ing:tortilla_de_maiz", "generica", [], []),
    "tostada de maiz horneada": ("ing:tostada_de_maiz_horneada", "generica", [], []),
    "tostada horneada de maiz": ("ing:tostada_de_maiz_horneada", "generica", [], []),
    "sope de maiz": ("ing:sope_de_maiz", "generica", [], []),
    "pasta de monito cocida": ("ing:pasta", "de_monito_cocida", [], []),
    "pasta cocida": ("ing:pasta", "cocida", [], []),
    "arroz": ("ing:arroz", "generica", [], []),
    "arroz cocido": ("ing:arroz", "cocido", [], []),
    "avena cocida": ("ing:avena", "cocida", [], []),
    "espagueti cocido": ("ing:espagueti", "cocido", [], []),
    "espaguetti cocido": ("ing:espagueti", "cocido", [], []),
    "fideo cocido": ("ing:fideo", "cocido", [], []),
    "elote cocido": ("ing:elote", "cocido", [], []),
    "elote desgranado cocido": ("ing:elote", "desgranado_cocido", [], []),
    "elote desgranado": ("ing:elote", "desgranado", [], []),
    "galletas marías": ("ing:galleta_maria", "generica", [], []),
    "galleta maría": ("ing:galleta_maria", "generica", [], []),
    "galletas habaneras": ("ing:galleta_habanera", "generica", [], []),
    "galleta habanera": ("ing:galleta_habanera", "generica", [], []),
    "aceitunas sin hueso": ("ing:aceituna", "sin_hueso", [], []),
    "aceituna sin hueso": ("ing:aceituna", "sin_hueso", [], []),
    "aceitunas": ("ing:aceituna", "generica", [], []),
    "jitomate en rodajas con oregano y limon": ("ing:jitomate", "rodajas_con_oregano_y_limon", [], ["ing:oregano", "ing:limon"]),
    "ciruela roja o amarilla": ("ing:ciruela", "roja_o_amarilla", [], []),
    "ciruela": ("ing:ciruela", "generica", [], []),
    "fresa rebanada": ("ing:fresa", "rebanada", [], []),
    "fresa entera": ("ing:fresa", "entera", [], []),
    "guayabas chicas": ("ing:guayaba", "chica", [], []),
    "guayaba": ("ing:guayaba", "generica", [], []),
    "mango ataulfo": ("ing:mango", "ataulfo", [], []),
    "mango": ("ing:mango", "generica", [], []),
    "melon picado": ("ing:melon", "picado", [], []),
    "melon": ("ing:melon", "generica", [], []),
    "papaya picada": ("ing:papaya", "picada", [], []),
    "papaya": ("ing:papaya", "generica", [], []),
    "pina picada": ("ing:pina", "picada", [], []),
    "pina": ("ing:pina", "generica", [], []),
    "sandia picada": ("ing:sandia", "picada", [], []),
    "sandia": ("ing:sandia", "generica", [], []),
    "platano dominico": ("ing:platano_dominico", "generica", [], []),
    "platano tabasco": ("ing:platano_tabasco", "generica", [], []),
    "platano": ("ing:platano", "generica", [], []),
    "uvas": ("ing:uva", "generica", [], []),
    "uva": ("ing:uva", "generica", [], []),
    "tangerina": ("ing:mandarina", "generica", [], []),
    "mandarina": ("ing:mandarina", "generica", [], []),
    "arandanos secos": ("ing:arandano_seco", "generica", [], []),
    "arandano seco": ("ing:arandano_seco", "generica", [], []),
    "almendras": ("ing:almendra", "generica", [], []),
    "almendra": ("ing:almendra", "generica", [], []),
    "cacahuates naturales": ("ing:cacahuate", "natural", [], []),
    "cacahuates": ("ing:cacahuate", "generica", [], []),
    "cacahuate": ("ing:cacahuate", "generica", [], []),
    "nuez": ("ing:nuez", "generica", [], []),
    "aceite": ("ing:aceite", "generica", [], []),
    "aceite de oliva": ("ing:aceite_de_oliva", "generica", [], []),
    "aguacate": ("ing:aguacate", "generica", [], []),
    "ajo": ("ing:ajo", "generica", [], []),
    "cebolla": ("ing:cebolla", "generica", [], []),
    "cebolla morada": ("ing:cebolla", "morada", [], []),
    "cilantro al gusto": ("ing:cilantro", "al_gusto", [], []),
    "especias al gusto": ("ing:especias", "al_gusto", [], []),
    "jugo de limon al gusto": ("ing:jugo_de_limon", "al_gusto", [], []),
    "limon": ("ing:limon", "generica", [], []),
    "oregano": ("ing:oregano", "generica", [], []),
    "pimienta": ("ing:pimienta", "generica", [], []),
    "sal": ("ing:sal", "generica", [], []),
    "vinagre": ("ing:vinagre", "generica", [], []),
    "chile guajillo": ("ing:chile_guajillo", "generica", [], []),
    "chile morita": ("ing:chile_morita", "generica", [], []),
    "chile de arbol": ("ing:chile_de_arbol", "generica", [], []),
    "epazote": ("ing:epazote", "generica", [], []),
    "acelga cocida": ("ing:acelga", "cocida", [], []),
    "acelgas": ("ing:acelga", "generica", [], []),
    "apio": ("ing:apio", "generica", [], []),
    "brocoli cocido": ("ing:brocoli", "cocido", [], []),
    "brocoli": ("ing:brocoli", "generico", [], []),
    "calabacita": ("ing:calabacita", "generica", [], []),
    "calabacita picada": ("ing:calabacita", "picada", [], []),
    "calabacita asada": ("ing:calabacita", "asada", [], []),
    "calabacita en rebanadas": ("ing:calabacita", "en_rebanadas", [], []),
    "calabaza": ("ing:calabaza", "generica", [], []),
    "champinon cocido": ("ing:champinon", "cocido", [], []),
    "champinones cocidos": ("ing:champinon", "cocidos", [], []),
    "champinones": ("ing:champinon", "generica", [], []),
    "hongos o setas cocidas": ("ing:seta", "cocida", [], []),
    "seta cocida": ("ing:seta", "cocida", [], []),
    "chayote cocido": ("ing:chayote", "cocido", [], []),
    "chayote hervido": ("ing:chayote", "hervido", [], []),
    "chayotes": ("ing:chayote", "generica", [], []),
    "chayote": ("ing:chayote", "generica", [], []),
    "chile poblano": ("ing:chile_poblano", "generica", [], []),
    "chile poblano en rajas": ("ing:chile_poblano", "en_rajas", [], []),
    "chicharo cocido": ("ing:chicharo", "cocido", [], []),
    "col cruda": ("ing:col", "cruda", [], []),
    "coliflor cocida": ("ing:coliflor", "cocida", [], []),
    "coliflor": ("ing:coliflor", "generica", [], []),
    "ejote cocido": ("ing:ejote", "cocido", [], []),
    "ejote": ("ing:ejote", "generica", [], []),
    "espinaca cocida": ("ing:espinaca", "cocida", [], []),
    "espinaca": ("ing:espinaca", "generica", [], []),
    "espinacas": ("ing:espinaca", "generica", [], []),
    "flor de calabaza": ("ing:flor_de_calabaza", "generica", [], []),
    "germen de alfalfa": ("ing:germen_de_alfalfa", "generica", [], []),
    "huitlacoche cocido": ("ing:huitlacoche", "cocido", [], []),
    "jicama": ("ing:jicama", "generica", [], []),
    "jitomate": ("ing:jitomate", "generica", [], []),
    "lechuga": ("ing:lechuga", "generica", [], []),
    "lechugas mixtas": ("ing:lechuga", "mixtas", [], []),
    "lechuga rebanada": ("ing:lechuga", "rebanada", [], []),
    "lechuga al gusto": ("ing:lechuga", "al_gusto", [], []),
    "nopal cocido": ("ing:nopal", "cocido", [], []),
    "nopales picados cocidos": ("ing:nopal", "picado_cocido", [], []),
    "nopales asados": ("ing:nopal", "asado", [], []),
    "nopales": ("ing:nopal", "generica", [], []),
    "nopal": ("ing:nopal", "generica", [], []),
    "pepino": ("ing:pepino", "generica", [], []),
    "pimiento cocido": ("ing:pimiento", "cocido", [], []),
    "pimiento rojo o verde al gusto": ("ing:pimiento", "rojo_o_verde", [], []),
    "verdolagas cocidas": ("ing:verdolaga", "cocida", [], []),
    "verdolagas": ("ing:verdolaga", "generica", [], []),
    "zanahoria": ("ing:zanahoria", "generica", [], []),
    "maiz pozolero": ("ing:maiz_pozolero", "generica", [], []),
    "amaranto tostado": ("ing:amaranto_tostado", "generica", [], []),
    "bolillo sin migajon": ("ing:bolillo_sin_migajon", "generica", [], []),
    "bollo de hamburguesa": ("ing:bollo_de_hamburguesa", "generica", [], []),
    "camote": ("ing:camote", "generica", [], []),
    "cereal de caja sin azucar": ("ing:cereal_de_caja_sin_azucar", "generica", [], []),
    "galletas de maiz horneadas sin grasa": ("ing:galletas_de_maiz_horneadas_sin_grasa", "generica", [], []),
    "granola baja en grasa": ("ing:granola_baja_en_grasa", "generica", [], []),
    "palomitas de maiz sin grasa": ("ing:palomitas_de_maiz_sin_grasa", "generica", [], []),
    "papa": ("ing:papa", "generica", [], []),
    "salvado de trigo": ("ing:salvado_de_trigo", "generica", [], []),
    "alubia": ("ing:alubia", "generica", [], []),
    "alverjon": ("ing:alverjon", "generica", [], []),
    "frijol entero": ("ing:frijol", "entero", [], []),
    "frijoles": ("ing:frijol", "generica", [], []),
    "frijol": ("ing:frijol", "generico", [], []),
    "garbanzo cocido": ("ing:garbanzo", "cocido", [], []),
    "garbanzo": ("ing:garbanzo", "generica", [], []),
    "garbanzos": ("ing:garbanzo", "generica", [], []),
    "haba seca cocida": ("ing:haba", "seca_cocida", [], []),
    "haba": ("ing:haba", "generica", [], []),
    "lenteja cocida": ("ing:lenteja", "cocida", [], []),
    "lenteja": ("ing:lenteja", "generica", [], []),
    "charales frescos": ("ing:charales_frescos", "generica", [], []),
    "jamon de pavo": ("ing:jamon_de_pavo", "generica", [], []),
    "pavo": ("ing:pavo", "generica", [], []),
    "jocoque": ("ing:jocoque", "generica", [], []),
    "semilla de girasol": ("ing:semilla_de_girasol", "generica", [], []),
    "semillas de calabaza": ("ing:semilla_de_calabaza", "generica", [], []),
}

SPECIAL_LABEL_MAP = {norm_key(k): v for k, v in SPECIAL_LABEL_MAP.items()}

# Additional entity definitions that appear only in SPECIAL_LABEL_MAP.
ENTITY_DEFS["ing:fideo"] = ("Fideo", "ingredient", "cereal", ["ingredient"], [], [], [])
ENTITY_DEFS["ing:chile_serrano"] = ("Chile serrano", "ingredient", "vegetable", ["ingredient"], ["mixture_component"], [], [])

# ---------------------------------------------------------------------------
# Curated facts for non-table pages (all verified against the PDF page text)
# ---------------------------------------------------------------------------

FOOD_GROUP_EXAMPLES = [
    # (page_physical, group, subgroup, label, entity_id)
    (7, "verduras", None, "acelgas", "ing:acelga"),
    (7, "verduras", None, "brócoli", "ing:brocoli"),
    (7, "verduras", None, "espinacas", "ing:espinaca"),
    (7, "verduras", None, "jitomate", "ing:jitomate"),
    (7, "frutas", None, "sandía", "ing:sandia"),
    (7, "frutas", None, "manzana", "ing:manzana"),
    (7, "frutas", None, "melón", "ing:melon"),
    (7, "cereales_y_tuberculos", "cereales", "maíz", "ing:maiz"),
    (7, "cereales_y_tuberculos", "cereales", "trigo", "ing:trigo"),
    (7, "cereales_y_tuberculos", "cereales", "centeno", "ing:centeno"),
    (7, "cereales_y_tuberculos", "cereales", "avena", "ing:avena"),
    (7, "cereales_y_tuberculos", "tuberculos", "papa", "ing:papa"),
    (7, "cereales_y_tuberculos", "tuberculos", "camote", "ing:camote"),
    (7, "cereales_y_tuberculos", "tuberculos", "yuca", "ing:yuca"),
    (8, "leguminosas", None, "frijoles", "ing:frijol"),
    (8, "leguminosas", None, "garbanzos", "ing:garbanzo"),
    (8, "leguminosas", None, "alverjones", "ing:alverjon"),
    (8, "alimentos_origen_animal", None, "pollo", "ing:pollo"),
    (8, "alimentos_origen_animal", None, "pescado", "ing:pescado"),
    (8, "alimentos_origen_animal", None, "res", "ing:carne_de_res"),
    (8, "alimentos_origen_animal", None, "cerdo", "ing:carne_de_cerdo"),
    (8, "alimentos_origen_animal", None, "queso", "ing:queso"),
    (8, "alimentos_origen_animal", None, "huevo", "ing:huevo"),
    (8, "leche_y_yogur", None, "leche", "ing:leche"),
    (8, "leche_y_yogur", None, "yogur", "ing:yogur"),
    (8, "aceites_y_grasas", "grasas_vegetales", "aceites", "ing:aceite"),
    (8, "aceites_y_grasas", "grasas_vegetales", "aguacate", "ing:aguacate"),
    (8, "aceites_y_grasas", "grasas_vegetales", "ajonjolí", "ing:ajonjoli"),
    (8, "aceites_y_grasas", "grasas_vegetales", "nuez", "ing:nuez"),
    (8, "aceites_y_grasas", "grasas_vegetales", "cacahuate", "ing:cacahuate"),
    (8, "aceites_y_grasas", "grasas_vegetales", "almendra", "ing:almendra"),
    (8, "aceites_y_grasas", "grasas_animales", "mayonesa", "ing:mayonesa"),
    (8, "aceites_y_grasas", "grasas_animales", "mantequilla", "ing:mantequilla"),
    (8, "aceites_y_grasas", "grasas_animales", "manteca", "ing:manteca"),
]

HAND_PORTIONS = [
    {"page": 9, "measure": "2 palmas ahuecadas", "food_group": "verduras", "equivalent_amount": "1 taza", "equivalent_ml": 240, "verify": ["2 palmas", "ahuecadas", "1 taza", "240 ml", "verduras"]},
    {"page": 9, "measure": "1 puño", "food_group": "frutas", "equivalent_amount": "1 taza", "equivalent_ml": 240, "verify": ["1 puño", "1 taza", "240 ml", "frutas"]},
    {"page": 9, "measure": "1 pulgar", "food_group": "grasa", "equivalent_amount": "1 cucharadita", "equivalent_ml": 5, "verify": ["1 pulgar", "1 cucharadita", "5 ml", "grasa"]},
    {"page": 9, "measure": "1 puño", "food_group": "leche", "equivalent_amount": "1 taza", "equivalent_ml": 240, "verify": ["1 puño", "1 taza", "240 ml", "leche"]},
    {"page": 9, "measure": "1/2 puño", "food_group": "cereales_o_leguminosas", "equivalent_amount": "1/2 taza", "equivalent_ml": 120, "verify": ["1/2 puño", "1/2 taza", "120 ml", "cereales", "leguminosas"]},
    {"page": 9, "measure": "1/3 de palma con el grosor del meñique", "food_group": "carne", "equivalent_amount": "1 porción de 30 g", "equivalent_grams": 30, "verify": ["1/3 de palma", "grosor del meñique", "1 porción", "30 g", "carne"]},
    {"page": 9, "measure": "la palma completa", "food_group": "carne", "equivalent_amount": "3 porciones de carne", "verify": ["palma completa", "3 porciones de carne"]},
]

HOME_MEASURES = [
    {"page": 9, "measure": "taza", "equivalent": "240 ml", "ml": 240, "verify": ["taza", "240 ml"]},
    {"page": 9, "measure": "cucharada", "equivalent": "15 ml", "ml": 15, "verify": ["cucharada", "15 ml"]},
    {"page": 9, "measure": "cucharadita", "equivalent": "5 ml", "ml": 5, "verify": ["cucharadita", "5 ml"]},
]

MEAL_PORTIONS = [
    {"page": 13, "meal": "desayuno", "portions": [
        {"group": "verdura", "count": 1}, {"group": "fruta", "count": 1},
        {"group": "cereales", "count": 2}, {"group": "alimentos_origen_animal", "count": 2},
        {"group": "leche", "count": 1}, {"group": "grasa", "count": 1},
    ]},
    {"page": 13, "meal": "colacion_matutina", "portions": [{"group": "fruta", "count": 1}]},
    {"page": 14, "meal": "comida", "portions": [
        {"group": "verduras", "count": 2}, {"group": "cereales", "count": 3},
        {"group": "leguminosas", "count": 1}, {"group": "alimentos_origen_animal", "count": 2},
        {"group": "grasa", "count": 2},
    ]},
    {"page": 14, "meal": "colacion_vespertina", "portions": [{"group": "fruta", "count": 1}]},
    {"page": 14, "meal": "cena", "portions": [
        {"group": "verdura", "count": 1}, {"group": "fruta", "count": 1},
        {"group": "cereales", "count": 2}, {"group": "alimento_origen_animal", "count": 1},
        {"group": "grasa", "count": 1},
    ]},
]

EXTRA_PORTIONS = [
    {"page": 15, "meal": "refrigerio_vespertino_o_post_ejercicio", "group": "fruta", "count": 1, "applies_to": "adolescentes_hombres_actividad_fisica_intensa", "verify": ["1 porción de Fruta", "refrigerio vespertino"]},
    {"page": 15, "meal": "comida", "group": "alimento_origen_animal", "count": 1, "applies_to": "adolescentes_hombres_actividad_fisica_intensa", "verify": ["1 porción de Alimento de Origen Animal", "comida"]},
    {"page": 15, "meal": "cena", "group": "cereal", "count": 1, "applies_to": "adolescentes_hombres_actividad_fisica_intensa", "verify": ["1 porción de Cereal", "cena"]},
]

# Examples on pages 13, 14 and the substitution example on page 15.
# Each entry is parsed after helpers are defined.
EXAMPLE_SPECS = [
    {"id": "example-p13-desayuno", "page": 13, "meal": "desayuno", "kind": "example_dish",
     "dish_title": "Huevos a la mexicana",
     "items": [
         ("ing:huevo", "huevos", "2 piezas", "huevo part of example dish"),
         ("ing:jitomate", "jitomate", "1 pieza", None),
         ("ing:aceite", "aceite", "1 cucharadita", None),
     ],
     "verify": ["huevos a la mexicana", "2 huevos", "1 jitomate", "1 cucharadita de aceite"]},
    {"id": "example-p13-desayuno-rest", "page": 13, "meal": "desayuno", "kind": "example_items",
     "items": [
         ("ing:pan_tostado", "pan tostado", "2 piezas", None),
         ("ing:leche_descremada", "leche descremada", "1 taza", None),
         ("ing:papaya", "papaya picada", "1 taza", None),
     ],
     "verify": ["2 piezas de pan tostado", "1 taza de leche descremada", "1 taza de papaya picada"]},
    {"id": "example-p13-colacion", "page": 13, "meal": "colacion_matutina", "kind": "example_item",
     "items": [("ing:manzana", "manzana", "1 pieza", None)],
     "verify": ["1 pieza", "de manzana"]},
    {"id": "example-p14-comida", "page": 14, "meal": "comida", "kind": "example_dish",
     "dish_title": "Bistec en salsa verde",
     "items": [
         ("ing:carne_de_res", "bistec de res", "60 g", "form:bistec"),
         ("ing:nopal", "nopales picados", "1 taza", "form:picado_cocido"),
         ("ing:aceite", "aceite", "2 cucharaditas", None),
     ],
     "verify": ["bistec en salsa verde", "60 g de bistec", "1 taza de nopales picados", "2 cucharaditas de aceite"]},
    {"id": "example-p14-comida-rest", "page": 14, "meal": "comida", "kind": "example_items",
     "items": [
         ("prep:frijoles_de_la_olla", "frijoles de la olla", "1/2 taza", None),
         ("ing:tortilla_de_maiz", "tortilla de maíz", "3 piezas", None),
     ],
     "verify": ["1/2 taza de frijoles de la olla", "3 tortillas de maíz"]},
    {"id": "example-p14-colacion", "page": 14, "meal": "colacion_vespertina", "kind": "example_item",
     "items": [("ing:durazno_amarillo", "durazno amarillo", "2 piezas", None)],
     "verify": ["2 piezas de", "durazno amarillo"]},
    {"id": "example-p14-cena", "page": 14, "meal": "cena", "kind": "example_dish",
     "dish_title": "Ensalada de atún",
     "items": [
         ("ing:atun", "atún", "30 g", None),
         ("ing:lechuga", "lechuga rebanada", "3 tazas", "form:rebanada"),
         ("ing:aceite_de_oliva", "aceite de oliva", "1 cucharadita", None),
     ],
     "verify": ["ensalada de atún", "30 g de atún", "3 tazas de lechuga rebanada", "1 cucharadita de aceite de oliva"]},
    {"id": "example-p14-cena-rest", "page": 14, "meal": "cena", "kind": "example_items",
     "items": [
         ("ing:galleta_habanera", "galletas habaneras", "8 piezas", None),
         ("ing:mandarina", "mandarina", "2 piezas", None),
     ],
     "verify": ["8 galletas habaneras", "2 piezas de mandarina"]},
]

SUBSTITUTION_EXAMPLES = [
    {"page": 15, "group": "frutas",
     "from_entity": "ing:manzana", "from_label": "manzana", "from_quantity": "1 pieza",
     "to_entity": "ing:papaya", "to_label": "papaya", "to_quantity": "1 taza",
     "verify": ["una manzana", "una taza de", "papaya", "grupo de frutas"]},
]

# Guidance / non-recipe mentions across pages. (page, entity_id or None, label, status, group, extra)
MENTION_SPECS = [
    (6, "bev:agua_simple", "agua simple", "recommended_action", None, {}),
    (31, "bev:agua_simple", "agua simple", "recommended_guidance", None, {}),
    (31, "bev:bebidas_azucaradas", "bebidas azucaradas", "avoid", None, {}),
    (31, "bev:bebidas_energizantes", "energizantes", "avoid", None, {}),
    (36, "bev:agua_simple", "agua simple", "recommended_guidance", None, {"documented_amount": {"min": 6, "max": 8, "unit": "vaso"}}),
    (37, "bev:agua_simple", "agua simple", "recommended_guidance", None, {}),
    (37, "bev:bebidas_azucaradas", "bebidas azucaradas", "avoid", None, {}),
    (37, "bev:bebidas_ultraprocesadas", "ultraprocesadas", "avoid", None, {}),
    (37, "bev:jugos", "jugos", "avoid", None, {}),
    (37, "bev:nectares", "néctares", "avoid", None, {}),
    (37, "bev:refrescos", "refrescos", "avoid", None, {}),
    (37, "ing:productos_ultraprocesados", "productos ultraprocesados", "avoid", None, {}),
    (39, "bev:bebidas_con_cafeina", "bebidas con cafeína", "warning_mention", None, {}),
    (39, "ing:edulcorantes", "edulcorantes", "warning_mention", None, {}),
    (40, None, "verduras", "recommended_guidance", "verduras", {}),
    (40, None, "frutas", "recommended_guidance", "frutas", {}),
    (40, "ing:alimentos_industrializados", "alimentos industrializados", "avoid", None, {}),
    (40, "ing:pescado", "pescado", "prefer_guidance", None, {}),
    (40, "ing:atun", "atún", "prefer_guidance", None, {}),
    (40, "ing:sardina", "sardina", "prefer_guidance", None, {}),
    (40, None, "aves", "prefer_guidance", "alimentos_origen_animal", {}),
    (40, "ing:pavo", "pavo", "prefer_guidance", None, {}),
    (40, "ing:pollo", "pollo sin piel", "prefer_guidance", None, {"form": "sin_piel"}),
    (40, "ing:carne_de_res", "res", "less_frequent_guidance", None, {}),
    (40, "ing:carne_de_cerdo", "cerdo", "less_frequent_guidance", None, {}),
    (40, "ing:leche_descremada", "leche", "prefer_guidance", None, {"form": "descremada"}),
    (40, "ing:yogur_descremado", "yogur", "prefer_guidance", None, {"form": "descremado_y_sin_azucar"}),
    (40, "ing:queso_blanco", "quesos blancos bajos en grasa", "prefer_guidance", None, {}),
    (40, "ing:queso_panela", "panela", "prefer_guidance", None, {}),
    (40, "ing:queso_cottage_o_requeson", "requesón o cottage", "prefer_guidance", None, {}),
    (41, "bev:agua_simple", "agua simple", "prefer_guidance", None, {}),
    (41, None, "frutas", "prefer_guidance", "frutas", {}),
    (41, "ing:productos_ultraprocesados", "bebidas o alimentos ultraprocesados", "avoid", None, {}),
    (41, "ing:azucar", "azúcar", "avoid", None, {}),
    (41, "ing:miel", "miel", "avoid", None, {}),
    (41, "ing:piloncillo", "piloncillo", "avoid", None, {}),
    (41, "bev:refrescos", "refrescos", "avoid", None, {}),
    (41, "bev:jugos", "jugos", "avoid", None, {}),
    (41, "bev:nectares", "néctares", "avoid", None, {}),
    (41, "ing:mermelada", "mermelada", "avoid", None, {}),
    (41, "ing:cajeta", "cajeta", "avoid", None, {}),
    (41, "ing:pasteles", "pasteles", "avoid", None, {}),
    (41, "ing:galletas", "galletas", "avoid", None, {}),
    (41, "ing:pan_dulce", "pan dulce", "avoid", None, {}),
    (41, "ing:postres", "postres", "avoid", None, {}),
    (41, "ing:dulces", "dulces", "avoid", None, {}),
    (41, "ing:chantilly", "chantilly", "avoid", None, {}),
    (41, "ing:almendra", "almendras", "prefer_guidance", None, {}),
    (41, "ing:aguacate", "aguacate", "prefer_guidance", None, {}),
    (41, "ing:crema", "crema", "avoid", None, {}),
    (41, "ing:mayonesa", "mayonesa", "avoid", None, {}),
    (41, "ing:margarina", "margarina", "avoid", None, {}),
    (41, "ing:mantequilla", "mantequilla", "avoid", None, {}),
    (41, "ing:manteca", "manteca", "avoid", None, {}),
    (41, "ing:tocino", "tocino", "avoid", None, {}),
    (41, "ing:aderezos", "aderezos", "avoid", None, {}),
    (41, "ing:frituras", "frituras", "avoid", None, {}),
    (41, "ing:empanizados", "empanizados", "avoid", None, {}),
    (41, "ing:capeados", "capeados", "avoid", None, {}),
    (41, "ing:hierbas_aromaticas", "hierbas aromáticas", "recommended_condiment", None, {}),
    (41, "ing:sal", "sal", "avoid_adding", None, {}),
    (41, "ing:cecina", "cecina", "avoid", None, {}),
    (41, "ing:embutidos", "embutidos", "avoid", None, {}),
    (41, "bev:agua_mineral", "agua mineral", "avoid", None, {}),
    (41, "bev:bebidas_hidratantes", "bebidas hidratantes", "avoid", None, {}),
    (41, "bev:bebidas_energizantes", "energizantes", "avoid", None, {}),
    (41, "ing:salsa_inglesa", "salsa inglesa", "avoid", None, {}),
    (41, "ing:concentrado_de_consome", "concentrado de consomé", "avoid", None, {}),
    (42, "ing:tortilla_de_maiz", "tortillas", "portion_tip", None, {"generic_label": True, "documented_amount": {"reduced_from": 6, "to_min": 1, "to_max": 2, "unit": "pieza"}}),
    (43, None, "verduras", "preparation_tip", "verduras", {}),
    (38, "bev:bebidas_no_alcoholicas", "bebidas no alcohólicas", "warning_label_context", None, {}),
]

# ---------------------------------------------------------------------------
# Parsing helpers
# ---------------------------------------------------------------------------

def run_pdftotext_bbox(pdf_path: Path) -> str:
    with tempfile.TemporaryDirectory() as td:
        out_html = Path(td) / "layout.html"
        subprocess.run(
            ["pdftotext", "-bbox-layout", str(pdf_path), str(out_html)],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        return out_html.read_text(encoding="utf-8")


def run_pdftotext_layout(pdf_path: Path) -> str:
    proc = subprocess.run(
        ["pdftotext", "-layout", str(pdf_path), "-"],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return proc.stdout.decode("utf-8")


def parse_bbox_pages(html_text: str):
    root = ET.fromstring(html_text)
    def tag(e):
        return e.tag.split("}")[-1]
    pages_xml = [e for e in root.iter() if tag(e) == "page"]
    pages = []
    for page_no, page in enumerate(pages_xml, 1):
        blocks = []
        for b in [e for e in page.iter() if tag(e) == "block"]:
            lines = []
            for l in b:
                if tag(l) != "line":
                    continue
                words = ["".join(w.itertext()) for w in l if tag(w) == "word"]
                if words:
                    lines.append(" ".join(words).strip())
            text = " ".join(lines).strip()
            blocks.append({
                "x": float(b.attrib.get("xMin", 0)),
                "y": float(b.attrib.get("yMin", 0)),
                "xmax": float(b.attrib.get("xMax", 0)),
                "ymax": float(b.attrib.get("yMax", 0)),
                "lines": lines,
                "text": text,
            })
        pages.append(blocks)
    return pages


def page_text_map(layout_text: str):
    raw_pages = layout_text.split("\f")
    return {i + 1: raw_pages[i] if i < len(raw_pages) else "" for i in range(len(raw_pages))}


def parse_fraction_amount(text: str):
    """Parse numeric amount at start of a quantity string."""
    s = text.strip().replace("½", " 1/2 ").replace("¼", " 1/4 ").replace("¾", " 3/4 ")
    s = s.replace("1 y 1/2", "1 1/2").replace(" y ", " ")
    s = re.sub(r"\s+", " ", s).strip()
    # Mixed number like "1 1/2"
    m = re.match(r"^(\d+)\s+(\d+)\s*/\s*(\d+)(?:\s|$)", s)
    if m:
        whole, num, den = int(m.group(1)), int(m.group(2)), int(m.group(3))
        rest = s[m.end():].strip()
        return round(whole + num / den, 6), f"{whole} {num}/{den}", rest
    # Fraction like "1/2"
    m = re.match(r"^(\d+)\s*/\s*(\d+)(?:\s|$)", s)
    if m:
        num, den = int(m.group(1)), int(m.group(2))
        rest = s[m.end():].strip()
        return round(num / den, 6), f"{num}/{den}", rest
    # Integer or decimal
    m = re.match(r"^(\d+(?:\.\d+)?)(?:\s|$)", s)
    if m:
        num_s = m.group(1)
        rest = s[m.end():].strip()
        val = float(num_s)
        frac = num_s
        return val, frac, rest
    return None, None, s


def parse_quantity_text(text: str):
    """Parse quantity text like '1/2 de taza', '70 g', '3 ½ cucharadas', 'al gusto'."""
    raw = re.sub(r"\s+", " ", text.strip())
    if not raw:
        return None
    if raw.lower() == "al gusto":
        return {"kind": "to_taste", "amount": None, "amount_fraction": None, "unit": None, "raw": raw}
    s = raw.replace("½", " 1/2 ").replace("¼", " 1/4 ").replace("¾", " 3/4 ")
    s = s.replace("1 y 1/2", "1 1/2")
    s = re.sub(r"\s+", " ", s).strip()
    amount, frac, rest = parse_fraction_amount(s)
    if amount is None:
        return None
    rest = rest.strip()
    rest = re.sub(r"^de\s+", "", rest, flags=re.I)
    unit_token = rest.split()[0] if rest else None
    unit_key = norm_key(unit_token or "")
    unit = UNIT_CANON.get(unit_key, unit_key or None)
    if unit is None:
        return None
    # Detect explicit grammatical plural typo such as "1 piezas".
    explicit_unit = unit_token.lower() if unit_token else ""
    return {
        "kind": "exact",
        "amount": amount,
        "amount_fraction": frac,
        "unit": unit,
        "unit_raw": explicit_unit or None,
        "raw": raw,
    }


def parse_parenthesized_quantity(segment: str):
    matches = re.findall(r"\(([^()]*)\)", segment)
    if len(matches) == 1:
        return parse_quantity_text(matches[0])
    return None


def merge_lines(lines):
    segs = []
    cont_end = (" con", " de", " y", " en", " al", " del", " la", " el", " los", " las", " o", " para", " sin", ":", ",", ";", " y")
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if not segs:
            segs.append(line)
            continue
        prev = segs[-1]
        open_paren = prev.count("(") > prev.count(")")
        cont = open_paren or line.startswith("(") or line[0].islower() or prev.endswith(cont_end)
        if cont:
            segs[-1] = prev + " " + line
        else:
            segs.append(line)
    return segs


def looks_like_ingredient_segment(seg: str) -> bool:
    if re.search(r"\([^()]*\)", seg):
        return True
    if seg.lower().endswith("al gusto"):
        return True
    if re.match(r"^\d+\s+\D", seg):
        return True
    return False


def split_compound_segment(seg: str):
    """Split special compound menu lines into multiple documented items."""
    s = seg.strip()
    if s.startswith("Guarnición:"):
        rest = s.split(":", 1)[1].strip()
        return [("garnish_explicit", rest)]
    if s.startswith("En el caldo agregar "):
        rest = s[len("En el caldo agregar "):].strip()
        return [("item", rest)]
    if s.startswith("Ensalada de verduras mixtas:"):
        return [("ensalada_compuesta", s)]
    # Two quantities joined with " con ": e.g. tostada ... (4 piezas) con frijoles ... (1/3 de taza)
    if len(re.findall(r"\([^()]*\)", s)) == 2 and " con " in s:
        left, right = s.split(" con ", 1)
        if re.search(r"\([^()]*\)", left) and re.search(r"\([^()]*\)", right):
            return [("item", left.strip()), ("item", right.strip())]
    return [("item", s)]


def parse_label_quantity(segment: str):
    """Return (label_without_quantity, quantity_obj, parenthetical_count)."""
    parens = re.findall(r"\([^()]*\)", segment)
    if len(parens) == 1:
        qty = parse_quantity_text(parens[0][1:-1])
        label = re.sub(r"\s*\([^()]*\)", "", segment, count=1).strip()
        return label, qty, 1
    if len(parens) == 0:
        if segment.lower().endswith("al gusto"):
            label = re.sub(r"\s*al gusto$", "", segment, flags=re.I).strip()
            return label, {"kind": "to_taste", "amount": None, "amount_fraction": None, "unit": None, "raw": "al gusto"}, 0
        m = re.match(r"^(\d+)\s+(.+)$", segment)
        if m:
            # e.g. 10 galletas marías
            qty = {"kind": "exact", "amount": int(m.group(1)), "amount_fraction": m.group(1), "unit": "pieza", "unit_raw": None, "unit_inferred_from_count": True, "raw": m.group(1)}
            return m.group(2).strip(), qty, 0
        return segment.strip(), None, 0
    return segment.strip(), None, len(parens)


BASE_ALIAS_MAP = None


def _base_alias_map():
    global BASE_ALIAS_MAP
    if BASE_ALIAS_MAP is None:
        m = {}
        for eid, (name, kind, category, roles, tags, aliases, components) in ENTITY_DEFS.items():
            if kind not in ("ingredient", "preparation", "beverage"):
                continue
            for label in [name] + aliases:
                m.setdefault(norm_key(label), (eid, "generica", list(components), []))
        BASE_ALIAS_MAP = m
    return BASE_ALIAS_MAP


def lookup_ingredient(raw_label: str, special_override: str | None = None):
    key = norm_key(raw_label)
    if key in SPECIAL_LABEL_MAP:
        ent, form, comps, related = SPECIAL_LABEL_MAP[key]
        return ent, form, list(comps), list(related)
    if (key + " al gusto") in SPECIAL_LABEL_MAP:
        ent, form, comps, related = SPECIAL_LABEL_MAP[key + " al gusto"]
        return ent, form, list(comps), list(related)
    if key in _base_alias_map():
        ent, form, comps, related = _base_alias_map()[key]
        return ent, form, list(comps), list(related)
    # fallback prefix matching for labels with a trailing form descriptor
    best = None
    for alias, (ent, form, comps, related) in SPECIAL_LABEL_MAP.items():
        if key == alias:
            return ent, form, list(comps), list(related)
        if key.startswith(alias + " "):
            if best is None or len(alias) > len(best[0]):
                suffix = key[len(alias):].strip()
                best = (alias, ent, suffix or form, comps, related)
    if best:
        _, ent, form, comps, related = best
        return ent, slug(form), list(comps), list(related)
    raise KeyError(f"Unmapped ingredient label: {raw_label!r} (key={key!r})")


def parse_dish_entity(title: str):
    title_clean = re.sub(r"\s+", " ", title.strip())
    if title_clean in DISH_MAP:
        return DISH_MAP[title_clean]
    for raw, ent in DISH_MAP.items():
        if norm_key(raw) == norm_key(title_clean):
            return ent
    raise KeyError(f"Unmapped dish title: {title_clean!r}")


# ---------------------------------------------------------------------------
# Occurrence accumulation
# ---------------------------------------------------------------------------

class Builder:
    def __init__(self):
        self.occurrences = []
        self.entities = {}
        for eid, (name, kind, category, roles, tags, aliases, components) in ENTITY_DEFS.items():
            self.entities[eid] = {
                "id": eid,
                "canonical_name": name,
                "kind": kind,
                "category": category,
                "roles": list(roles),
                "tags": list(tags),
                "aliases": list(aliases),
                "components": list(components),
                "variants": [],
                "occ_refs": [],
                "component_occ_refs": [],
                "equivalence_refs": [],
                "ambiguity_ids": [],
            }
        self._counter = Counter()
        self.audit = []

    def _id(self, prefix):
        self._counter[prefix] += 1
        return f"{prefix}-{self._counter[prefix]:04d}"

    def add_occurrence(self, *, entity_id, label, page_physical, context, quantity=None,
                       form=None, components=None, related_entities=None, record_type="item",
                       source_note=None):
        if entity_id is not None and entity_id not in self.entities:
            raise KeyError(f"Unknown entity id: {entity_id}")
        printed = page_physical - 1 if 2 <= page_physical <= 45 else None
        occ_id = self._id(f"occ-p{page_physical}")
        occ = {
            "id": occ_id,
            "record_type": record_type,
            "entity_id": entity_id,
            "label": label,
            "page_physical": page_physical,
            "page_printed": printed,
            "context": context,
            "form": form,
            "quantity": quantity,
            "components": components or [],
            "related_entities": related_entities or [],
        }
        if source_note:
            occ["source_note"] = source_note
        self.occurrences.append(occ)
        if entity_id is not None:
            ent = self.entities[entity_id]
            ent["occ_refs"].append(occ_id)
            if form and form != "generica" and form != "generico":
                if form not in ent["variants"]:
                    ent["variants"].append(form)
            if label and norm_key(label) != norm_key(ent["canonical_name"]):
                if label not in ent["aliases"]:
                    ent["aliases"].append(label)
            if context.get("garnish_explicit"):
                if "explicit_garnish_label" not in ent["tags"]:
                    ent["tags"].append("explicit_garnish_label")
        for comp in (components or []):
            if comp in self.entities:
                self.entities[comp]["component_occ_refs"].append(occ_id)
        return occ_id

    def add_audit(self, page, kind, source_count, parsed_count, unmatched):
        self.audit.append({
            "page_physical": page,
            "page_printed": page - 1,
            "kind": kind,
            "source_units": source_count,
            "parsed_units": parsed_count,
            "unmatched_units": unmatched,
        })


# ---------------------------------------------------------------------------
# Page number audit
# ---------------------------------------------------------------------------

def extract_page_numbers(bbox_pages):
    numbers = {}
    for pno, blocks in enumerate(bbox_pages, 1):
        cands = []
        for b in blocks:
            t = b["text"].strip()
            if re.fullmatch(r"\d{1,2}", t) and b["y"] < 60:
                cands.append(int(t))
        if pno in (1, 46):
            if cands:
                raise ValueError(f"Unexpected page number on page {pno}: {cands}")
            numbers[pno] = None
        else:
            if len(cands) != 1 or cands[0] != pno - 1:
                raise ValueError(f"Page {pno}: printed number mismatch {cands} (expected {pno-1})")
            numbers[pno] = cands[0]
    return numbers


# ---------------------------------------------------------------------------
# Menu extraction (pages 16-29, bbox columns)
# ---------------------------------------------------------------------------

def parse_menus(bbox_pages, builder, pages_audit):
    menus = []
    for pno in range(16, 30):
        blocks = bbox_pages[pno - 1]
        labels = {}
        cm_merged = []
        menu_nums = {}
        content_blocks = []
        for b in blocks:
            t = b["text"].strip()
            if not t:
                continue
            if t in SECTION_LABELS or t.startswith("CM "):
                if t in ("Desayuno", "CM", "Comida", "CV", "Cena"):
                    labels[t] = b["y"]
                elif t.startswith("CM "):
                    cm_merged.append(b)
            if re.fullmatch(r"\d{1,2}", t) and b["y"] < 85 and b["x"] < 300:
                menu_nums["L" if b["x"] < 150 else "R"] = int(t)
                continue
            if re.fullmatch(r"\d{1,2}", t) and b["x"] >= 300 and b["y"] < 60:
                continue
            if t in ("Desayuno", "CM", "Comida", "CV", "Cena", "MENÚ SALUDABLE"):
                continue
            if b["y"] < 85:
                continue
            if t.startswith("CM "):
                b = dict(b)
                b["lines"] = list(b["lines"])
                b["lines"][0] = b["lines"][0][3:].strip()
                b["text"] = t[3:].strip()
                b["_merged_cm"] = True
            content_blocks.append(b)

        if set(menu_nums.keys()) != {"L", "R"}:
            raise ValueError(f"Page {pno}: menu numbers not found: {menu_nums}")
        cm_y = labels.get("CM")
        if cm_y is None and cm_merged:
            cm_y = cm_merged[0]["y"]
        cv_y = labels["CV"]

        source_block_count = len(content_blocks)
        parsed_blocks = 0
        for col in ("L", "R"):
            cbs = [b for b in content_blocks if (b["x"] < 150 if col == "L" else b["x"] >= 150)]
            cbs.sort(key=lambda b: b["y"])
            if not cbs or cm_y is None or cv_y is None:
                raise ValueError(f"Page {pno} col {col}: missing content or anchors")
            cm_block = min(cbs, key=lambda b: abs(b["y"] - cm_y))
            after = [b for b in cbs if b["y"] > cm_block["y"] + 5]
            cv_block = min(after, key=lambda b: abs(b["y"] - cv_y)) if after else None
            if cv_block is None:
                raise ValueError(f"Page {pno} col {col}: CV block not found")
            sec_blocks = {s: [] for s in SECTION_ORDER}
            for b in cbs:
                if b is cm_block:
                    sec_blocks["colacion_matutina"].append(b)
                elif b is cv_block:
                    sec_blocks["colacion_vespertina"].append(b)
                elif b["y"] < cm_block["y"] - 1:
                    sec_blocks["desayuno"].append(b)
                elif b["y"] < cv_block["y"] - 1:
                    sec_blocks["comida"].append(b)
                else:
                    sec_blocks["cena"].append(b)

            menu = {
                "number": menu_nums[col],
                "page_physical": pno,
                "page_printed": pno - 1,
                "column": "left" if col == "L" else "right",
                "sections": {},
            }
            for sec in SECTION_ORDER:
                out_blocks = []
                for block_idx, b in enumerate(sec_blocks[sec]):
                    parsed_blocks += 1
                    segs = merge_lines(b["lines"])
                    if not segs:
                        raise ValueError(f"Empty block page {pno} {col} {sec}")
                    block_type = "dish"
                    dish_occ_id = None
                    dish_entity = None
                    items_out = []
                    markers = []
                    # Classify first segment: marker, dish title, or direct items.
                    lead_segs = []
                    if segs and segs[0].strip() == "Fruta fresca":
                        markers.append("Fruta fresca")
                        marker_occ = builder.add_occurrence(
                            entity_id=None,
                            label="Fruta fresca",
                            page_physical=pno,
                            context={"kind": "menu", "menu_number": menu["number"], "menu_column": menu["column"],
                                     "meal_slot": sec, "block_index": block_idx},
                            record_type="menu_marker",
                        )
                        items_out.append(marker_occ)
                        segs = segs[1:]
                        block_type = "component_group"
                    elif segs and segs[0].startswith("Guarnición:"):
                        block_type = "component_group"
                    elif segs and segs[0].startswith("En el caldo agregar"):
                        block_type = "component_group"
                    else:
                        if segs and not looks_like_ingredient_segment(segs[0]) and not segs[0].startswith(("Guarnición:", "En el caldo agregar")):
                            if len(segs) == 1 or not looks_like_ingredient_segment(segs[0]):
                                # Leading title is the first merged segment unless the block is a single-item / snack block.
                                # Snack blocks and small blocks begin with ingredient segments (they contain quantities).
                                title = segs[0]
                                dish_entity = parse_dish_entity(title)
                                ent = builder.entities[dish_entity]
                                is_prep = ent["kind"] == "preparation"
                                block_type = "preparation" if is_prep else "dish"
                                dish_occ_id = builder.add_occurrence(
                                    entity_id=dish_entity,
                                    label=title,
                                    page_physical=pno,
                                    context={"kind": "menu", "menu_number": menu["number"], "menu_column": menu["column"],
                                             "meal_slot": sec, "block_index": block_idx},
                                    record_type="menu_preparation" if is_prep else "menu_dish",
                                )
                                items_out.append(dish_occ_id)
                                segs = segs[1:]
                        else:
                            block_type = "component_group"

                    # Parse remaining segments as direct items.
                    for seg in segs:
                        for kind, piece in split_compound_segment(seg):
                            base_context = {
                                "kind": "menu",
                                "menu_number": menu["number"],
                                "menu_column": menu["column"],
                                "meal_slot": sec,
                                "block_index": block_idx,
                            }
                            if kind == "garnish_explicit":
                                base_context["garnish_explicit"] = True
                            if kind == "ensalada_compuesta":
                                # Special compound line: salad + oil quantities.
                                mveg = re.search(r"^(Ensalada de verduras mixtas):\s*(.*?)\s*\(([^()]*)\)\s*,\s*aceite de oliva\s*\(([^()]*)\)", piece, flags=re.I)
                                if not mveg:
                                    raise ValueError(f"Unexpected salad compound: {piece}")
                                comps_labels = [x.strip() for x in re.split(r",", mveg.group(2)) if x.strip()]
                                veg_qty = parse_quantity_text(mveg.group(3))
                                oil_qty = parse_quantity_text(mveg.group(4))
                                comp_ids = []
                                for lab in comps_labels:
                                    if lab == "lechuga":
                                        comp_ids.append("ing:lechuga")
                                    elif lab == "jitomate":
                                        comp_ids.append("ing:jitomate")
                                    elif lab == "cebolla morada":
                                        comp_ids.append("ing:cebolla")
                                    else:
                                        raise KeyError(f"Unknown salad component {lab}")
                                occ_id = builder.add_occurrence(
                                    entity_id="prep:ensalada_de_verduras_mixtas",
                                    label="Ensalada de verduras mixtas",
                                    page_physical=pno,
                                    context=base_context,
                                    form="componentes_explicitos",
                                    quantity=None,
                                    components=comp_ids,
                                    record_type="menu_preparation",
                                    source_note="documented subquantities: verduras 1 taza (shared), aceite de oliva 2 cucharaditas",
                                )
                                items_out.append(occ_id)
                                oil_occ = builder.add_occurrence(
                                    entity_id="ing:aceite_de_oliva",
                                    label="Aceite de oliva",
                                    page_physical=pno,
                                    context=base_context,
                                    quantity=oil_qty,
                                    record_type="menu_item",
                                    source_note="quantity belongs to Ensalada de verduras mixtas compound line",
                                )
                                items_out.append(oil_occ)
                                # Record the shared vegetable quantity as a structured child fact on the parent occurrence.
                                builder.occurrences[-2]["documented_subquantities"] = [
                                    {"components": comp_ids, "quantity": veg_qty}
                                ]
                                continue
                            label, qty, paren_count = parse_label_quantity(piece)
                            key = norm_key(label)
                            # Special case: instruction-scoped vegetables.
                            if key.startswith("en el caldo agregar "):
                                label = label[len("En el caldo agregar "):].strip()
                                key = norm_key(label)
                            # Normalize label for lookup; "Té sin azúcar" has no quantity.
                            if key == "te sin azucar":
                                builder.add_occurrence(
                                    entity_id="bev:te_sin_azucar",
                                    label=label,
                                    page_physical=pno,
                                    context=base_context,
                                    quantity=None,
                                    record_type="menu_item",
                                )
                                items_out.append(builder.occurrences[-1]["id"])
                                continue
                            try:
                                ent_id, form, comps, related = lookup_ingredient(label)
                            except KeyError as exc:
                                raise KeyError(f"{exc} | page {pno} menu {menu['number']} section {sec} block {block_idx} segment {piece!r}")
                            if isinstance(qty, dict) and qty.get("kind") == "to_taste" and form in (None, "generica", "generico"):
                                form = "al_gusto"
                            occ_type = "menu_item"
                            if ent_id.startswith("prep:"):
                                occ_type = "menu_preparation"
                            if ent_id.startswith("bev:"):
                                occ_type = "menu_beverage"
                            occ_id = builder.add_occurrence(
                                entity_id=ent_id,
                                label=label,
                                page_physical=pno,
                                context=base_context,
                                quantity=qty,
                                form=form,
                                components=comps,
                                related_entities=related,
                                record_type=occ_type,
                            )
                            items_out.append(occ_id)
                    out_blocks.append({
                        "block_index": block_idx,
                        "type": block_type,
                        "dish_entity_id": dish_entity,
                        "title_occurrence_id": dish_occ_id,
                        "markers": markers,
                        "occurrence_ids": items_out,
                    })
                menu["sections"][sec] = out_blocks
            menus.append(menu)
        parsed_menu_count = sum(1 for m in menus if m["page_physical"] == pno)
        if parsed_menu_count != 2:
            raise ValueError(f"Page {pno}: expected 2 menus, got {parsed_menu_count}")
        builder.add_audit(pno, "menu_blocks", source_block_count, parsed_blocks, source_block_count - parsed_blocks)
        pages_audit[pno] = {"parsed_blocks": parsed_blocks, "source_blocks": source_block_count}
    menus.sort(key=lambda m: m["number"])
    if [m["number"] for m in menus] != list(range(1, 29)):
        raise ValueError("Menus numbering is not contiguous 1..28")
    return menus


# ---------------------------------------------------------------------------
# Exchange table extraction (pages 10-12, bbox cells)
# ---------------------------------------------------------------------------

EXCHANGE_GROUPS = [
    {"page": 10, "group": "verduras", "group_label": "Verduras", "side": "left", "x": (0, 120, 120, 195), "y": (100, 560), "expected": 24},
    {"page": 10, "group": "frutas", "group_label": "Frutas", "side": "right", "x": (195, 285, 285, 400), "y": (100, 560), "expected": 26},
    {"page": 11, "group": "alimentos_origen_animal", "group_label": "Alimentos de origen animal", "side": "left", "x": (0, 125, 125, 190), "y": (115, 452), "expected": 21},
    {"page": 11, "group": "cereales", "group_label": "Cereales", "side": "right", "x": (190, 300, 300, 400), "y": (115, 560), "expected": 24},
    {"page": 11, "group": "leche", "group_label": "Leche", "side": "left", "x": (0, 125, 125, 190), "y": (480, 560), "expected": 3},
    {"page": 12, "group": "leguminosas", "group_label": "Leguminosas", "side": "left", "x": (0, 120, 120, 190), "y": (115, 290), "expected": 7},
    {"page": 12, "group": "aceites_y_grasas", "group_label": "Aceites y grasas", "side": "right", "x": (190, 285, 285, 400), "y": (115, 290), "expected": 10},
]

META_PATTERNS = [
    "RACIÓN", "ES IGUAL", "Alimento", "Cantidad", "Fuente:", "LISTA PARA",
    "Esta Guía", "plan de", "Acude", "personal", "Nutrición",
    "alimentación", "calorías", "menús", "personas", "bajar", "peso",
    "forma", "segura", "para que", "entregue", "Alimentos de origen",
    "Leche es igual",
]


def is_table_meta(text: str) -> bool:
    t = text.strip()
    if not t:
        return True
    if re.fullmatch(r"\d{1,2}", t):
        return True
    if any(p.lower() in t.lower() for p in META_PATTERNS):
        return True
    if len(t) > 80:
        return True
    return False


def parse_exchange_tables(bbox_pages, builder, pages_audit):
    rows = []
    basis = {
        "code": "sistema_mexicano_alimentos_equivalentes_5a_edicion",
        "pages_physical": [10, 11, 12],
        "pages_printed": [9, 10, 11],
    }
    for spec in EXCHANGE_GROUPS:
        pno = spec["page"]
        blocks = bbox_pages[pno - 1]
        ix0, ix1, qx0, qx1 = spec["x"]
        y0, y1 = spec["y"]
        items = []
        qtys = []
        for b in blocks:
            if not (y0 < b["y"] < y1):
                continue
            if is_table_meta(b["text"]):
                continue
            if ix0 <= b["x"] < ix1:
                items.append(b)
            elif qx0 <= b["x"] < qx1:
                qtys.append(b)
        items.sort(key=lambda b: b["y"])
        if len(items) != spec["expected"] or len(qtys) != spec["expected"]:
            raise ValueError(f"Exchange page {pno} {spec['group']}: items={len(items)} qtys={len(qtys)} expected={spec['expected']}")
        used = set()
        matched = 0
        for row_idx, ib in enumerate(items, 1):
            ic = (ib["y"] + ib["ymax"]) / 2
            best_j = None
            best_d = 999.0
            for j, qb in enumerate(qtys):
                if j in used:
                    continue
                qc = (qb["y"] + qb["ymax"]) / 2
                d = abs(ic - qc)
                if d < best_d:
                    best_d = d
                    best_j = j
            if best_j is None or best_d > 18:
                raise ValueError(f"Unmatched exchange row page {pno} {spec['group']}: {ib['text']!r} dist={best_d}")
            used.add(best_j)
            matched += 1
            qb = qtys[best_j]
            item_text = re.sub(r"\s+", " ", ib["text"]).strip()
            qty_text = re.sub(r"\s+", " ", qb["text"]).strip()
            qty = parse_quantity_text(qty_text)
            if qty is None:
                raise ValueError(f"Unparseable exchange quantity {qty_text!r} for {item_text!r} page {pno}")
            ent_id, form, comps, related = lookup_ingredient(item_text)
            context = {
                "kind": "exchange_table",
                "table_group": spec["group"],
                "table_side": spec["side"],
                "row_index": row_idx,
            }
            occ_id = builder.add_occurrence(
                entity_id=ent_id,
                label=item_text,
                page_physical=pno,
                context=context,
                quantity=qty,
                form=form,
                components=comps,
                related_entities=related,
                record_type="exchange_item",
            )
            row = {
                "id": f"eq-{spec['group']}-{row_idx:03d}",
                "group": spec["group"],
                "group_label": spec["group_label"],
                "page_physical": pno,
                "page_printed": pno - 1,
                "table_side": spec["side"],
                "row_index": row_idx,
                "item": item_text,
                "entity_id": ent_id,
                "form": form,
                "quantity": qty,
                "occurrence_id": occ_id,
            }
            rows.append(row)
            builder.entities[ent_id]["equivalence_refs"].append(row["id"])
        if len(used) != len(qtys):
            raise ValueError(f"Leftover exchange quantities page {pno} {spec['group']}")
        group_count = sum(1 for r in rows if r["group"] == spec["group"])
        builder.add_audit(pno, f"exchange_rows:{spec['group']}", len(items), matched, len(items) - matched)
        pages_audit.setdefault(pno, {})[f"exchange_{spec['group']}"] = matched
    return rows, basis


# ---------------------------------------------------------------------------
# Curated pages: examples, mentions, portions, hand measures
# ---------------------------------------------------------------------------

def verify_terms(page_texts, page, terms, label):
    normalized_page = norm_key(page_texts.get(page, ""))
    for term in terms:
        nt = norm_key(term)
        if nt and nt not in normalized_page:
            raise ValueError(f"Verification failed for {label} on page {page}: {term!r}")


def add_examples(builder, page_texts):
    examples = []
    for spec in EXAMPLE_SPECS:
        verify_terms(page_texts, spec["page"], spec["verify"], spec["id"])
        ctx_base = {
            "kind": "meal_example",
            "example_id": spec["id"],
            "meal_slot": spec["meal"],
        }
        dish_occ_id = None
        if spec.get("dish_title"):
            dish_ent = parse_dish_entity(spec["dish_title"])
            dish_occ_id = builder.add_occurrence(
                entity_id=dish_ent,
                label=spec["dish_title"],
                page_physical=spec["page"],
                context=ctx_base,
                record_type="example_dish",
            )
        item_recs = []
        for ent_id, label, qty_text, note in spec["items"]:
            qty = parse_quantity_text(qty_text)
            form = None
            if note and note.startswith("form:"):
                form = note.split(":", 1)[1]
            elif ent_id == "ing:carne_de_res":
                form = "bistec"
            occ_id = builder.add_occurrence(
                entity_id=ent_id,
                label=label,
                page_physical=spec["page"],
                context=ctx_base,
                quantity=qty,
                form=form,
                record_type="example_item",
            )
            item_recs.append({"entity_id": ent_id, "label": label, "quantity": qty, "occurrence_id": occ_id})
        examples.append({
            "id": spec["id"],
            "page_physical": spec["page"],
            "page_printed": spec["page"] - 1,
            "meal_slot": spec["meal"],
            "kind": spec["kind"],
            "dish_entity_id": parse_dish_entity(spec["dish_title"]) if spec.get("dish_title") else None,
            "dish_occurrence_id": dish_occ_id,
            "items": item_recs,
        })
    substitutions = []
    for spec in SUBSTITUTION_EXAMPLES:
        verify_terms(page_texts, spec["page"], spec["verify"], "substitution_example")
        ctx = {"kind": "exchange_example", "exchange_group": spec["group"]}
        from_qty = parse_quantity_text(spec["from_quantity"])
        to_qty = parse_quantity_text(spec["to_quantity"])
        from_occ = builder.add_occurrence(
            entity_id=spec["from_entity"],
            label=spec["from_label"],
            page_physical=spec["page"],
            context=ctx,
            quantity=from_qty,
            record_type="exchange_example",
        )
        to_occ = builder.add_occurrence(
            entity_id=spec["to_entity"],
            label=spec["to_label"],
            page_physical=spec["page"],
            context=ctx,
            quantity=to_qty,
            record_type="exchange_example",
        )
        substitutions.append({
            "page_physical": spec["page"],
            "page_printed": spec["page"] - 1,
            "group": spec["group"],
            "from": {"entity_id": spec["from_entity"], "label": spec["from_label"], "quantity": from_qty, "occurrence_id": from_occ},
            "to": {"entity_id": spec["to_entity"], "label": spec["to_label"], "quantity": to_qty, "occurrence_id": to_occ},
        })
    return examples, substitutions


def add_food_group_examples(builder, page_texts):
    out = []
    page_verify = defaultdict(list)
    for page, group, subgroup, label, ent in FOOD_GROUP_EXAMPLES:
        page_verify[page].append((group, subgroup, label, ent))
    for page, entries in page_verify.items():
        text = norm_key(page_texts.get(page, ""))
        for group, subgroup, label, ent in entries:
            if norm_key(label) not in text:
                raise ValueError(f"Food group example {label!r} not found on page {page}")
            ctx = {"kind": "food_group_example", "food_group": group}
            if subgroup:
                ctx["subgroup"] = subgroup
            occ_id = builder.add_occurrence(
                entity_id=ent,
                label=label,
                page_physical=page,
                context=ctx,
                record_type="food_group_example",
            )
            out.append({
                "page_physical": page,
                "page_printed": page - 1,
                "group": group,
                "subgroup": subgroup,
                "label": label,
                "entity_id": ent,
                "occurrence_id": occ_id,
            })
    return out


def add_hand_measures(builder, page_texts):
    hand_out = []
    for item in HAND_PORTIONS:
        verify_terms(page_texts, item["page"], item["verify"], "hand_portion")
        eqty = parse_quantity_text(item["equivalent_amount"].replace(" de ", " "))
        # For '1 porción de 30 g', preserve the documented 30 g separately instead of parsing as unit.
        if item["food_group"] == "carne" and item["equivalent_amount"] == "1 porción de 30 g":
            eqty = {"kind": "documented_equivalent", "amount": 1, "amount_fraction": "1", "unit": "porcion", "grams": 30, "raw": "1 porción de 30 g"}
        entry = {
            "page_physical": item["page"],
            "page_printed": item["page"] - 1,
            "measure": item["measure"],
            "food_group": item["food_group"],
            "equivalent": item["equivalent_amount"],
            "quantity": eqty,
            "equivalent_ml": item.get("equivalent_ml"),
            "equivalent_grams": item.get("equivalent_grams"),
        }
        hand_out.append(entry)
    home_out = []
    for item in HOME_MEASURES:
        verify_terms(page_texts, item["page"], item["verify"], "home_measure")
        home_out.append({
            "page_physical": item["page"],
            "page_printed": item["page"] - 1,
            "measure": item["measure"],
            "equivalent": item["equivalent"],
            "ml": item["ml"],
        })
    return hand_out, home_out


def add_mentions(builder, page_texts):
    out = []
    for idx, (page, ent_id, label, status, group, extra) in enumerate(MENTION_SPECS, 1):
        verify_terms(page_texts, page, [label], f"mention-{idx}")
        ctx = {"kind": "guidance_mention", "status": status}
        if group:
            ctx["food_group"] = group
        if extra.get("form"):
            ctx["qualifier"] = extra["form"]
        if extra.get("generic_label"):
            ctx["generic_label"] = True
        occ_kwargs = dict(
            entity_id=ent_id,
            label=label,
            page_physical=page,
            context=ctx,
            quantity=None,
            form=extra.get("form"),
            record_type="guidance_mention",
        )
        occ_id = builder.add_occurrence(**occ_kwargs)
        if "documented_amount" in extra:
            builder.occurrences[-1]["documented_amount"] = extra["documented_amount"]
        out.append({
            "page_physical": page,
            "page_printed": page - 1,
            "entity_id": ent_id,
            "label": label,
            "status": status,
            "food_group": group,
            "documented_amount": extra.get("documented_amount"),
            "occurrence_id": occ_id,
        })
    return out


# ---------------------------------------------------------------------------
# Curated ambiguities
# ---------------------------------------------------------------------------

def build_ambiguities(builder):
    occs = builder.occurrences

    def find_occ(pred):
        return [o["id"] for o in occs if pred(o)]

    # helper
    by_page_label = lambda page, label_sub: find_occ(lambda o: o["page_physical"] == page and label_sub.lower() in o["label"].lower())

    ambiguities = [
        {
            "id": "amb-te-sin-azucar-no-quantity",
            "pages_physical": [23, 26],
            "pages_printed": [22, 25],
            "topic": "beverage_without_quantity",
            "description": "'Té sin azúcar' is documented as a beverage without a quantity; quantity is left unspecified.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "bev:te_sin_azucar"),
        },
        {
            "id": "amb-privacy-personal-form",
            "pages_physical": [3, 45],
            "pages_printed": [2, 44],
            "topic": "personal_data_excluded",
            "description": "Pages with blank personal-data or name fields were not extracted; no personal data is stored.",
            "occurrence_refs": [],
        },
        {
            "id": "amb-no-complete-recipes",
            "pages_physical": [13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29],
            "pages_printed": [12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28],
            "topic": "no_full_recipe_metadata",
            "description": "The document lists menus and serving examples, not complete recipes: no preparation instructions, cooking times, temperatures or recipe yields are documented. None were invented.",
            "occurrence_refs": [],
        },
        {
            "id": "amb-al-gusto-unquantified",
            "pages_physical": [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29],
            "pages_printed": [15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28],
            "topic": "to_taste_without_quantity",
            "description": "Seasonings, sauces and some vegetables are documented only as 'al gusto' without a numeric amount; quantity is recorded as to_taste.",
            "occurrence_refs": find_occ(lambda o: isinstance(o.get("quantity"), dict) and o["quantity"].get("kind") == "to_taste"),
        },
        {
            "id": "amb-shared-quantity-mixtures",
            "pages_physical": sorted({o["page_physical"] for o in occs if o.get("components") and o.get("quantity")}),
            "pages_printed": sorted({o["page_printed"] for o in occs if o.get("components") and o.get("quantity")}),
            "topic": "shared_quantity_in_compound_food",
            "description": "Compound lines such as 'Jitomate y cebolla (1 taza)' have a single quantity shared by multiple ingredients; it is preserved on the compound entity and not split among components.",
            "occurrence_refs": find_occ(lambda o: (
                (o.get("entity_id") in {eid for eid, e in builder.entities.items() if e.get("category") == "mixture"})
                or (o.get("entity_id") == "ing:verduras_mixtas" and isinstance(o.get("quantity"), dict) and bool(o.get("components")))
                or (o.get("entity_id") == "prep:ensalada_de_verduras_mixtas" and "documented_subquantities" in o)
            )),
        },
        {
            "id": "amb-verduras-mixtas-variable",
            "pages_physical": [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29],
            "pages_printed": [15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28],
            "topic": "variable_or_unspecified_vegetable_mix",
            "description": "'Verduras mixtas' is often unspecified; some occurrences list explicit components, which are stored as components with one shared quantity. Generic mentions of 'verduras' are not assigned specific vegetables.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "ing:verduras_mixtas"),
        },
        {
            "id": "amb-salsa-verde-o-roja",
            "pages_physical": [17, 18, 21],
            "pages_printed": [16, 17, 20],
            "topic": "alternative_sauce_not_resolved",
            "description": "Some dishes allow 'salsa verde o roja'; both options are linked but the choice is not resolved.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "prep:salsa_verde_o_roja"),
        },
        {
            "id": "amb-salsa-mexicana-vs-pico-de-gallo",
            "pages_physical": [29],
            "pages_printed": [28],
            "topic": "possible_synonym_not_merged",
            "description": "'Salsa mexicana' and 'Pico de gallo' are kept as separate preparations; no synonym merge was assumed without explicit equivalence.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") in ("prep:salsa_mexicana", "prep:pico_de_gallo")),
        },
        {
            "id": "amb-sopa-monito-spelling",
            "pages_physical": [17],
            "pages_printed": [16],
            "topic": "spelling_pending",
            "description": "'moñito' in the soup/pasta name is preserved as documented; the intended pasta term is not assumed.",
            "occurrence_refs": find_occ(lambda o: "moñito" in o["label"].lower() or "monito" in (o.get("form") or "")),
        },
        {
            "id": "amb-huevo-plural-typo",
            "pages_physical": [27],
            "pages_printed": [26],
            "topic": "unit_plural_typo",
            "description": "One menu line says '1 piezas'; normalized to one piece while preserving the source label context.",
            "occurrence_refs": find_occ(lambda o: o["page_physical"] == 27 and isinstance(o.get("quantity"), dict) and o["quantity"].get("raw") == "1 piezas"),
        },
        {
            "id": "amb-salsa-jitomate-pieces",
            "pages_physical": [24],
            "pages_printed": [23],
            "topic": "unit_for_sauce_documented_as_pieces",
            "description": "'Salsa de jitomate natural (2 piezas)' documents pieces for a sauce; recorded as documented, without converting to grams or cups.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "prep:salsa_de_jitomate_natural" and o["page_physical"] == 24),
        },
        {
            "id": "amb-galletas-maria-counts",
            "pages_physical": [23, 26],
            "pages_printed": [22, 25],
            "topic": "varying_counts_and_unit_wording",
            "description": "Galletas marías appear as '10 galletas marías' (count without parentheses) and 'Galletas marías (5 piezas)', and as a 5-piece exchange portion; each documented amount is preserved.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "ing:galleta_maria"),
        },
        {
            "id": "amb-pan-tostado-units",
            "pages_physical": [11, 13, 16, 17, 20, 24, 25, 29],
            "pages_printed": [10, 12, 15, 16, 19, 23, 24, 28],
            "topic": "piece_vs_slice_units",
            "description": "Pan tostado appears as pieces in menus/examples and as a slice in the exchange list; both unit labels are kept as documented.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") == "ing:pan_tostado"),
        },
        {
            "id": "amb-tortilla-vs-tostada-horneada",
            "pages_physical": [11, 21, 29],
            "pages_printed": [10, 20, 28],
            "topic": "possible_preparation_synonym_not_merged",
            "description": "'Tortilla de maíz horneada' and 'Tostada de maíz horneada' are kept under separate ingredient entries because the source uses both terms; they are not assumed identical.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") in ("ing:tortilla_de_maiz", "ing:tostada_de_maiz_horneada") and o.get("form") == "horneada"),
        },
        {
            "id": "amb-garlic-soup-compound-line",
            "pages_physical": [29],
            "pages_printed": [28],
            "topic": "compound_line_split",
            "description": "The line 'Tostada horneada de maíz (4 piezas) con frijoles machacados (1/3 de taza)' was split into its two documented quantities; the joint serving relation is preserved in context.",
            "occurrence_refs": find_occ(lambda o: o["page_physical"] == 29 and o.get("entity_id") in ("ing:tostada_de_maiz_horneada", "prep:frijoles_machacados")),
        },
        {
            "id": "amb-salad-compound-line",
            "pages_physical": [29],
            "pages_printed": [28],
            "topic": "compound_line_subquantities",
            "description": "The salad line on page 29 lists vegetables (1 taza) and olive oil (2 cucharaditas) in one sentence; both are captured, with the vegetable amount shared and not split.",
            "occurrence_refs": find_occ(lambda o: o["page_physical"] == 29 and o.get("entity_id") in ("prep:ensalada_de_verduras_mixtas", "ing:aceite_de_oliva")),
        },
        {
            "id": "amb-grouped-dish-variants",
            "pages_physical": [16, 18, 19, 20, 21, 22, 23, 24, 26, 27, 28, 29],
            "pages_printed": [15, 17, 18, 19, 20, 21, 22, 23, 25, 26, 27, 28],
            "topic": "variants_grouped_not_discarded",
            "description": "Plural/spelling/naming variants and related variants (e.g., omelette de espinaca/espinacas, sándwich de queso/queso blanco, sopes/sopes de pollo, chayote con queso/chayotes al horno con queso, huevo en salsa verde/huevos ahogados) are grouped under one dish entity while every source title and ingredient/quantity variant is preserved in occurrences.",
            "occurrence_refs": [],
        },
        {
            "id": "amb-alternative-exchange-items",
            "pages_physical": [11, 12],
            "pages_printed": [10, 11],
            "topic": "combined_alternative_items",
            "description": "Exchange entries such as 'Bistec de res o cerdo', 'Carne de pollo, res o cerdo', 'Carne molida de pulpa de res o cerdo' and 'Queso cottage o requesón' describe alternatives in one row; they are kept as combined entities with component alternatives instead of inventing separate quantities.",
            "occurrence_refs": find_occ(lambda o: o.get("record_type") == "exchange_item" and o.get("entity_id") in ("ing:bistec_de_res_o_cerdo", "ing:carne_de_pollo_res_o_cerdo", "ing:carne_molida_pulpa_res_o_cerdo", "ing:queso_cottage_o_requeson")),
        },
        {
            "id": "amb-generic-prep-states",
            "pages_physical": [17, 19, 20, 21, 22, 23, 24, 26, 27, 28, 29],
            "pages_printed": [16, 18, 19, 20, 21, 22, 23, 25, 26, 27, 28],
            "topic": "unspecified_preparation_state",
            "description": "Items such as 'Nopales (1 taza)', 'Frijoles (1/2 taza)', 'Arroz (1/4 de taza)', 'Calabacita (1 taza)' or 'Chayotes (1 taza)' do not state raw/cooked state; state is left unspecified unless the source says cocido/hervido/picado/asado.",
            "occurrence_refs": find_occ(lambda o: o.get("label") in ("Nopales", "Nopal", "Frijoles", "Frijol", "Arroz", "Calabacita", "Chayotes", "Champiñones", "Elote desgranado")),
        },
        {
            "id": "amb-mandarina-tangerina",
            "pages_physical": [22, 27],
            "pages_printed": [21, 26],
            "topic": "alias_tangerina",
            "description": "The source uses both 'Mandarina' and 'Tangerina'; grouped under mandarina with tangerina as an alias, preserving the source label on each occurrence.",
            "occurrence_refs": find_occ(lambda o: o["label"].lower() == "tangerina"),
        },
        {
            "id": "amb-platano-varieties",
            "pages_physical": [10, 16, 17, 20, 21, 25, 28],
            "pages_printed": [9, 15, 16, 19, 20, 24, 27],
            "topic": "variety_distinct_entities",
            "description": "Generic 'Plátano', 'Plátano dominico' and 'Plátano tabasco' have different documented exchange/portion quantities and are kept as distinct entities rather than merged.",
            "occurrence_refs": find_occ(lambda o: o.get("entity_id") in ("ing:platano", "ing:platano_dominico", "ing:platano_tabasco")),
        },
        {
            "id": "amb-aguacate-variable-portion",
            "pages_physical": [22],
            "pages_printed": [21],
            "topic": "portion_variation_preserved",
            "description": "Ceviche de pescado documents Aguacate (2/3 de pieza) whereas most other menus use 1/3; the documented amount is preserved without normalization to 1/3.",
            "occurrence_refs": find_occ(lambda o: o["page_physical"] == 22 and o.get("entity_id") == "ing:aguacate"),
        },
        {
            "id": "amb-no-explicit-annex",
            "pages_physical": [7, 8, 9, 10, 11, 12, 13, 14, 15],
            "pages_printed": [6, 7, 8, 9, 10, 11, 12, 13, 14],
            "topic": "reference_tables_not_labeled_annex",
            "description": "No section is explicitly titled 'Anexo'; the exchange lists, hand portions, food-group examples and example meals are reference/annex-like material and are all inventoried on their pages.",
            "occurrence_refs": [],
        },
        {
            "id": "amb-hand-measures-no-derived-weights",
            "pages_physical": [9],
            "pages_printed": [8],
            "topic": "no_computed_weight_for_palm",
            "description": "The hand guide gives 30 g for 1/3 palm and '3 porciones de carne' for a full palm; no total gram weight was computed for the full palm.",
            "occurrence_refs": [],
        },
        {
            "id": "amb-cooking-terms-no-instructions",
            "pages_physical": [16, 29],
            "pages_printed": [15, 28],
            "topic": "technique_only_in_name",
            "description": "Cooking methods appear only as dish/ingredient descriptors (e.g., a la plancha, al horno, empapelado, asados); no instructions were extracted or reconstructed.",
            "occurrence_refs": [],
        },
    ]
    occ_by_id = {o["id"]: o for o in occs}
    for amb in ambiguities:
        if amb["occurrence_refs"]:
            pages = sorted({occ_by_id[oid]["page_physical"] for oid in amb["occurrence_refs"]})
            amb["pages_physical"] = pages
            amb["pages_printed"] = [p - 1 for p in pages]
        for ent in builder.entities.values():
            if set(ent["occ_refs"]) & set(amb["occurrence_refs"]):
                ent["ambiguity_ids"].append(amb["id"])
    return ambiguities


def build_coverage(builder, menus, exchange_rows, examples, substitutions, food_groups, hand_portions,
                   home_measures, mentions, ambiguities, page_numbers, pages_audit):
    kind_counts = Counter()
    for ent in builder.entities.values():
        kind_counts[ent["kind"]] += 1
    index_dishes = sorted([e["id"] for e in builder.entities.values() if e["kind"] == "dish"])
    index_preparations = sorted([e["id"] for e in builder.entities.values() if e["kind"] == "preparation" or "preparation" in e["roles"]])
    index_beverages = sorted([e["id"] for e in builder.entities.values() if e["kind"] == "beverage" or "beverage" in e["roles"]])
    index_garnishes = sorted([e["id"] for e in builder.entities.values() if "garnish" in e["roles"]])
    index_ingredients = sorted([e["id"] for e in builder.entities.values() if e["kind"] in ("ingredient", "preparation") or "ingredient" in e["roles"]])
    exchange_by_group = Counter(r["group"] for r in exchange_rows)
    record_types = Counter(o["record_type"] for o in builder.occurrences)
    page_records = []
    occ_by_page = defaultdict(list)
    for o in builder.occurrences:
        occ_by_page[o["page_physical"]].append(o["id"])
    for pno in range(1, 47):
        label, relevance, method = PAGE_PLAN[pno]
        page_records.append({
            "page_physical": pno,
            "page_printed": page_numbers.get(pno),
            "content_class": label,
            "culinary_relevance": relevance,
            "extraction_method": method,
            "is_recipe": False,
            "notes": {
                1: "image cover; no extractable text",
                3: "blank personal-data form; excluded for privacy",
                45: "closing page with blank name line; excluded for privacy",
                46: "image back cover; no extractable text",
            }.get(pno, None),
            "occurrence_count": len(occ_by_page.get(pno, [])),
            "occurrence_refs": occ_by_page.get(pno, []),
        })
    coverage = {
        "pages_total": 46,
        "pages_with_text": sum(1 for pno in range(1, 47) if pno not in (1, 46)),
        "pages_blank_or_image": [1, 46],
        "printed_numbering": {"first_printed_page": 1, "first_physical_page": 2, "last_printed_page": 44, "last_physical_page": 45, "offset": 1},
        "menu_pages_physical": list(range(16, 30)),
        "menu_pages_printed": list(range(15, 29)),
        "menus_total": len(menus),
        "menu_sections_total": sum(len(m["sections"]) for m in menus),
        "menu_blocks_total": sum(len(blocks) for m in menus for blocks in m["sections"].values()),
        "exchange_rows_total": len(exchange_rows),
        "exchange_rows_by_group": dict(sorted(exchange_by_group.items())),
        "example_groups_total": len(examples),
        "example_dishes_total": sum(1 for e in examples if e["dish_entity_id"]),
        "substitution_examples_total": len(substitutions),
        "food_group_examples_total": len(food_groups),
        "hand_portions_total": len(hand_portions),
        "home_measures_total": len(home_measures),
        "meal_portion_recommendations_total": len(MEAL_PORTIONS),
        "extra_portion_guidance_total": len(EXTRA_PORTIONS),
        "guidance_mentions_total": len(mentions),
        "occurrences_total": len(builder.occurrences),
        "occurrences_by_record_type": dict(sorted(record_types.items())),
        "entities_total": len(builder.entities),
        "entities_by_kind": dict(sorted(kind_counts.items())),
        "index_counts": {
            "dishes": len(index_dishes),
            "preparations": len(index_preparations),
            "beverages": len(index_beverages),
            "garnishes": len(index_garnishes),
            "ingredients": len(index_ingredients),
        },
        "distinct_source_dish_titles": len({o["label"] for o in builder.occurrences if o["record_type"] == "menu_dish"}),
        "ambiguities_total": len(ambiguities),
        "page_audit": pages_audit,
        "audit_summary": {
            "units_checked": sum(a["source_units"] for a in builder.audit),
            "units_parsed": sum(a["parsed_units"] for a in builder.audit),
            "unmatched_units": sum(a["unmatched_units"] for a in builder.audit),
        },
    }
    return coverage, {
        "dishes": index_dishes,
        "preparations": index_preparations,
        "beverages": index_beverages,
        "garnishes": index_garnishes,
        "ingredients": index_ingredients,
    }, page_records


def build_inventory(pdf_path: Path):
    bbox_html = run_pdftotext_bbox(pdf_path)
    layout_text = run_pdftotext_layout(pdf_path)
    bbox_pages = parse_bbox_pages(bbox_html)
    if len(bbox_pages) != 46:
        raise ValueError(f"Expected 46 pages, got {len(bbox_pages)}")
    page_texts = page_text_map(layout_text)
    page_numbers = extract_page_numbers(bbox_pages)

    builder = Builder()
    pages_audit = {}
    menus = parse_menus(bbox_pages, builder, pages_audit)
    exchange_rows, exchange_basis = parse_exchange_tables(bbox_pages, builder, pages_audit)
    examples, substitutions = add_examples(builder, page_texts)
    food_groups = add_food_group_examples(builder, page_texts)
    hand_portions, home_measures = add_hand_measures(builder, page_texts)
    mentions = add_mentions(builder, page_texts)

    # Curated meal portions: verify page keywords.
    for mp in MEAL_PORTIONS:
        verify_terms(page_texts, mp["page"], ["Incluye", f"{mp['portions'][0]['count']} porción"], f"meal_portion-{mp['page']}-{mp['meal']}")
    for ep in EXTRA_PORTIONS:
        verify_terms(page_texts, ep["page"], ep["verify"], "extra_portion")

    ambiguities = build_ambiguities(builder)
    coverage, indexes, page_records = build_coverage(
        builder, menus, exchange_rows, examples, substitutions, food_groups,
        hand_portions, home_measures, mentions, ambiguities, page_numbers, pages_audit,
    )

    # Preserve every source label variant observed for each entity.
    for eid, ent in builder.entities.items():
        labels = sorted({o["label"] for o in builder.occurrences if o.get("entity_id") == eid})
        ent["source_labels"] = labels

    # Deterministic ordering of entities by id.
    entities = {eid: builder.entities[eid] for eid in sorted(builder.entities)}

    inventory = {
        "schema_version": SCHEMA_VERSION,
        "source_id": SOURCE_ID,
        "description": "Structured culinary inventory for later catalog normalization; contains only factual names, quantities, page references and context. No instructions, prose, personal data or source paths are stored.",
        "scope": {
            "pages_total": 46,
            "full_recipes_found": 0,
            "recipe_like_pages_physical": [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29],
            "example_pages_physical": [13, 14, 15],
            "exchange_pages_physical": [10, 11, 12],
            "food_group_reference_pages_physical": [7, 8, 9],
            "guidance_mention_pages_physical": [6, 31, 36, 37, 39, 40, 41, 42, 43],
            "non_culinary_pages_physical": [1, 2, 3, 4, 5, 30, 32, 33, 34, 35, 38, 44, 45, 46],
            "privacy_excluded_pages_physical": [3, 45],
        },
        "equivalence_basis": exchange_basis,
        "pages": page_records,
        "indexes": indexes,
        "entities": entities,
        "occurrences": builder.occurrences,
        "menus": menus,
        "equivalences": {
            "exchange_list": exchange_rows,
            "hand_portions": hand_portions,
            "home_measures": home_measures,
            "meal_portions": MEAL_PORTIONS,
            "extra_portions": EXTRA_PORTIONS,
            "substitution_examples": substitutions,
        },
        "examples": examples,
        "food_group_examples": food_groups,
        "mentions": mentions,
        "ambiguities": ambiguities,
        "coverage": coverage,
    }
    return inventory


def main(argv=None):
    parser = argparse.ArgumentParser(description="Extract cartera PDF to structured culinary inventory.")
    parser.add_argument("--pdf", required=True, type=Path, help="Path to local source PDF")
    parser.add_argument("--output", required=True, type=Path, help="Output JSON path")
    args = parser.parse_args(argv)
    inventory = build_inventory(args.pdf)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(inventory, ensure_ascii=False, indent=2, sort_keys=False)
    args.output.write_text(text + "\n", encoding="utf-8")
    cov = inventory["coverage"]
    print(f"Wrote {args.output}")
    print(f"pages={cov['pages_total']} menus={cov['menus_total']} exchange_rows={cov['exchange_rows_total']} "
          f"occurrences={cov['occurrences_total']} entities={cov['entities_total']} ambiguities={cov['ambiguities_total']} "
          f"audit_unmatched={cov['audit_summary']['unmatched_units']}")


if __name__ == "__main__":
    main()
