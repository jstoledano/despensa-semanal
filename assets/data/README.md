# Datos semilla

Catálogo app v2 generado de forma reproducible a partir de
`tool/catalog/cartera_inventory.json` (inventario validado
`cartera-inventory-1`). Los tres archivos comparten `schema_version = 1` y
`catalog_version = 2`.

- `ingredients.json`: 136 ingredientes y preparaciones utilizables como insumo
  (14 originales aprobados sin cambios + 122 ampliados) y bebidas no
  cuantificadas solo en el índice documental.
- `recipes.json`: 36 recetas operativas (5 aprobadas originales sin cambios +
  31 ampliadas marcadas con `culinary_review_pending`).
- `documentary.json`: índice compacto con referencias de las 306 entidades del
  inventario (88 platillos, 185 ingredientes, 21 preparaciones y 12 bebidas),
  enlace a ids de app, cantidades originales, páginas, ambigüedades y motivos
  concretos de pendientes.

## Esquema de `ingredients.json` y `recipes.json`

Compatible con `lib/domain/`. Las cantidades se serializan como cadenas
decimales exactas y las unidades canónicas son `g`, `ml` y `piece`.

- `ingredients.json`: `schema_version`, `catalog_version`, `ingredients[]` con
  `id`, `name`, `category`, `canonical_unit`, alias y etiquetas opcionales.
- `recipes.json`: `schema_version`, `catalog_version`, `recipes[]` con `id`,
  `name`, `instructions`, `base_servings`, `ingredients[]`, `source` y campos
  opcionales. Cada receta ampliada conserva `base_servings = 1` por ser
  ración individual de menú o ejemplo documentado.

La procedencia de las cinco recetas aprobadas originales se mantiene intacta.
Las recetas ampliadas citan página impresa, página física del PDF, menú/ejemplo
y ocurrencias en `source`. Sus instrucciones solo describen los ingredientes
documentados; no inventan pasos culinarios y quedan pendientes de redacción
culinaria y revisión del propietario.

## Esquema de `documentary.json`

Metadatos superiores:

- `schema_version`, `catalog_version`, `source_inventory_schema`, `source_id`.
- `entity_count`: 306.
- `app_counts`: totales de ingredientes/recetas y cuántos son originales
  aprobados.
- `menu_block_summary`: 28 menús, 213 bloques (101 de platillo, 1 de
  preparación, 111 de grupo de componentes), 102 variantes documentadas y su
  estado (`approved`, `operational`, `pending`).
- `conversion_rules`: reglas aplicadas (tazas/cucharadas solo a ml; sin
  conversión de volumen a masa; fracciones no representables sin redondear;
  unidades incompatibles pendientes).
- `entities[]`: una entrada por cada entidad del inventario.
- `examples[]`: los 8 grupos de comida de ejemplo, con sus cantidades y
  vínculo a receta cuando aplica.
- `ambiguities[]`: las 25 ambigüedades documentales con páginas y referencias.

Cada entrada de `entities[]` contiene:

- `entity_id`, `kind` (`dish`, `ingredient`, `preparation`, `beverage`),
  `name`, `source_labels`, `aliases`, `source_variants`.
- `app_kind` (`ingredient`, `recipe` o `null`) y `app_ids[]` (una receta puede
  tener varias variantes; `null`/vacío cuando solo es documental).
- `review_status`: `approved` (entradas originales aprobadas),
  `pending_review` (entrada nueva o variante pendiente) o `documentary_only`
  (sin datos operativos completos).
- `pages_physical[]` y `pages_printed[]`.
- `quantities[]`: cantidades originales con `kind` (`exact`, `to_taste`,
  `missing`), `raw`, `amount_fraction`, `unit`, `pages_physical[]` y
  `shared_component: true` cuando solo aparece como componente de una mezcla
  sin cantidad propia. No se omiten ingredientes sin cuantificar.
- `pending[]`: motivos concretos con código y detalle, por ejemplo
  `to_taste`, `missing_quantity`, `non_representable_fraction`,
  `incompatible_unit`, `unit_mismatch`, `ingredient_without_canonical_unit`,
  `duplicate_ingredient`, `preparation_block_pending` o revisión pendiente.
- `ambiguity_ids[]`, `occurrence_refs[]` y, si aplica,
  `component_occurrence_refs[]`.
- `recipe_variants[]` en platillos y en el bloque de preparación: `title`,
  `source_title`, `app_recipe_id`, `status` (`approved`, `operational`,
  `pending`), `blocks[]` con referencias de menú, `items[]` con cantidades
  originales y `app_ingredient_id`, `example` cuando viene de un ejemplo, y
  `pending[]`.

## Reglas de conversión y separación de pendientes

- Se usa `amount_fraction` exacto, nunca el flotante aproximado del inventario.
- `1 taza = 240 ml`, `1 cucharada = 15 ml`, `1 cucharadita = 5 ml`; `g` y
  `piece` se conservan. No se convierte volumen a masa ni pieza a gramos.
- Fracciones no representables exactamente (por ejemplo `1/3 pieza`) se
  conservan como fracción original y quedan como pendientes; no se redondean.
- Unidades sin factor validado (`rebanada`, `lata`, `porcion`, `vaso`) se
  marcan como incompatibles; no se convierten a `g`, `ml` o `piece`.
- Un platillo solo genera receta operativa si todos sus ingredientes tienen
  cantidad exacta, unidad convertible compatible con la unidad canónica del
  ingrediente y enlace de app. Los bloques repetidos idénticos se deduplican;
  las variantes documentadas distintas se conservan.
- Las preparaciones con cantidad documentada se representan como
  ingredientes/preparaciones de app; no se inventan cantidades de sus
  componentes.

## Procedencia y auditoría de las cinco recetas aprobadas

Fuente documental principal: PDF original `CARTERA_ALIMENTACION_2024_DIGITAL.pdf`
(46 páginas físicas). La paginación impresa corresponde a la página física
menos uno (portada inicial y final sin número). La copia markdown local se usó
únicamente para referenciar líneas.

Cada receta aprobada conserva su trazabilidad en `source` con página impresa,
página física del PDF, líneas del markdown, día/comida cuando aplica y nombre
del platillo. Las medidas caseras se convirtieron solo como volumen con la
tabla de la propia cartera (página impresa 8 / PDF 9). No se hicieron
conversiones de volumen a masa ni se infirieron rendimientos en gramos.

| Receta | Página impresa | Página PDF | Líneas MD | Estado |
| --- | --- | --- | --- | --- |
| Huevos a la mexicana | 12 | 13 | 374-376 | verificada |
| Ensalada de atún | 13 | 14 | 406-408 | verificada |
| Quesadillas con flor de calabaza | 16 | 17 | 485-490 | verificada |
| Pollo con verdolagas | 18 | 19 | 594-603 | verificada |
| Omelette de champiñones | 25 | 26 | 890-895 | verificada |

Cotejo de cantidades contra el PDF:

- Huevos a la mexicana: 2 huevos, 1 jitomate y 1 cucharadita de aceite
  (5 ml). Coincide.
- Ensalada de atún: 30 g de atún, 3 tazas de lechuga rebanada (720 ml) y
  1 cucharadita de aceite de oliva (5 ml). Coincide.
- Quesadillas con flor de calabaza: flor de calabaza 1 taza (240 ml), queso
  panela 80 g, tortilla de maíz 2 piezas y aceite 1 cucharadita (5 ml).
  Coincide.
- Pollo con verdolagas: pollo 60 g, verdolagas 1 taza (240 ml), arroz rojo
  1/4 de taza (60 ml), aceite 1 cucharadita (5 ml) y tortilla de maíz 2
  piezas. Coincide.
- Omelette de champiñones: claras de huevo 4 piezas, champiñones 1/2 taza
  (120 ml), tortilla de maíz 2 piezas y aceite 1 cucharadita (5 ml).
  Coincide.

`base_servings = 1` se conserva porque las recetas provienen de menús diarios
de una persona (plan de 1,500 kcal, página impresa 11 / PDF 12) o de ejemplos
de una comida individual con el conteo de porciones indicado (páginas impresas
12-13 / PDF 13-14).

El autor aprobó las cantidades documentales y una ración individual por
receta para las cinco recetas originales, además de las redacciones propias.
Las 14 entradas originales de `ingredients.json` se conservan sin cambios,
incluidos sus nombres, categorías e ids.

## Reproducción y pruebas

```bash
python3 tool/catalog/build_app_catalog.py           # regenera los tres JSON
python3 tool/catalog/build_app_catalog.py --check   # verifica determinismo
python3 -m unittest tool/catalog/test_build_app_catalog.py tool/catalog/test_cartera.py
flutter test test/data/seed_catalog_test.dart test/data/seed_bundle_test.dart \
  test/data/local_catalog_test.dart test/data/documentary_catalog_test.dart
```

## Límites de los datos v2

- 36 recetas son operativas y completas (5 aprobadas + 31 nuevas pendientes de
  revisión culinaria). 66 variantes documentadas quedan como pendientes por
  `to_taste`, fracciones no representables, unidades incompatibles, mezcla de
  unidades o cantidad faltante.
- 138 entidades quedan solo en el índice documental porque no tienen una
  unidad canónica utilizable (bebidas sin cantidad, ingredientes solo
  documentados «al gusto» o solo en `rebanada`, y componentes de mezclas sin
  cantidad propia).
- El uso de `ml` para lechuga, champiñones, verdolagas, flor de calabaza,
  arroz y otras preparaciones expresa únicamente el volumen documentado en
  tazas/cucharadas; no implica equivalencia en masa. Si se requiere masa,
  exige un factor específico validado.
- No se inventaron rendimientos finales, tiempos, dificultad, técnicas,
  conservación ni pasos culinarios; esos metadatos permanecen desconocidos o
  pendientes de revisión del propietario.
- Quedan fuera recetas con cantidades «al gusto», componentes compuestos sin
  desglose o fracciones no decimales como `1/3 de pieza` mientras no exista
  decisión de modelado para representarlas sin redondear.
