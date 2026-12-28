# Datos semilla

Catálogo inicial versionado en JSON, compatible con los modelos de
`lib/domain/`. Cantidades serializadas como cadenas decimales exactas.

## Esquema

- `schema_version`: entero; versión actual soportada: `1`.
- `catalog_version`: entero positivo; ambos archivos deben compartirlo.
- `ingredients.json`: objeto con la lista `ingredients`.
- `recipes.json`: objeto con la lista `recipes`.

## Procedencia y auditoría

Fuente documental principal: PDF original `CARTERA_ALIMENTACION_2024_DIGITAL.pdf`
(46 páginas físicas). La paginación impresa corresponde a la página física
menos uno (portada inicial y final sin número). La copia markdown local se usó
únicamente para referenciar líneas.

Cada receta conserva su trazabilidad en `source` con página impresa, página
física del PDF, líneas del markdown, día/comida cuando aplica y nombre del
platillo. Las medidas caseras se convirtieron solo como volumen con la tabla
de la propia cartera (página impresa 8 / PDF 9): `1 taza = 240 ml`,
`1 cucharada = 15 ml`, `1 cucharadita = 5 ml`. No se hicieron conversiones de
volumen a masa ni se infirieron rendimientos en gramos.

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

## Validación del catálogo inicial

El autor aprobó las cantidades documentales y una ración individual por
receta (`base_servings = 1`) para las cinco recetas. También aprobó las
redacciones propias con estas precisiones culinarias:

- La ensalada usa 30 g de atún listo para consumir. La fuente no especifica
  la presentación, por lo que el ingrediente sigue siendo «Atún».
- Las quesadillas se calientan hasta que el relleno esté caliente. El queso
  panela no tiene que fundirse.

El autor aprobó registrar el arroz rojo preparado como ingrediente compuesto
de 60 ml sin desglosarlo en ingredientes crudos.

## Límites de los datos

- El uso de `ml` para lechuga, champiñones, verdolagas, flor de calabaza y
  arroz rojo expresa únicamente el volumen documentado en tazas; no implica
  equivalencia en masa. Si se requiere masa, exige factor específico validado.
- Quedan fuera recetas con cantidades «al gusto», otros componentes
  compuestos sin desglose o fracciones no decimales como `1/3 de pieza`.
