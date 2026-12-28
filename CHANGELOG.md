# Changelog

Todos los cambios relevantes de Despensa Semanal se documentan aquí.
El formato se basa en Keep a Changelog y las versiones usan `versión+compilación`.

## [0.3.0+4] - 2026-12-28

### Añadido

- Catálogo app v2 reproducible a partir de la guía mexicana de alimentación
  como referencia documental: 136 ingredientes (14 originales aprobados sin
  cambios + 122 ampliados) y 36 recetas operativas (5 aprobadas originales +
  31 pendientes de revisión culinaria).
- Índice documental de 306 fichas (88 platillos, 185 ingredientes, 21
  preparaciones y 12 bebidas) con cantidades originales, páginas físicas e
  impresas, ambigüedades y motivos concretos de pendientes; sin inventar
  cantidades, conversiones ni rendimientos.
- Herramientas reproducibles en `tool/catalog`: extracción del inventario desde
  el PDF de la cartera, validación, pruebas y generador determinista de los
  assets (`build_app_catalog.py --check`).
- Persistencia del índice documental y del catálogo empaquetado en SQLite con
  esquema v7; la migración v6→v7 es idempotente y conserva plan, inventario,
  precios, lotes, variantes y preferencias personales.
- Interfaz Cartera integrada en Recetas, operativa sin conexión: búsqueda sin
  acentos y por alias, filtros por tipo de ficha y por disponibilidad
  (calculable o pendiente), ficha con cantidades originales, estados
  documentales, páginas y motivos legibles; las recetas operativas pueden
  abrirse o añadirse al plan sin duplicar. La búsqueda principal de recetas
  también pliega acentos y alias de ingredientes.
- Pruebas de migración v5/v6→v7, arranque offline con las 306 fichas, API de
  filtros/búsqueda/enlaces de app y flujos de interfaz de Cartera con SQLite.

### Cambiado

- Versión de aplicación actualizada a `0.3.0+4`.
- De 88 platillos, 32 son planificables y generan las 36 recetas operativas;
  los 56 restantes son solo documentales y conservan su motivo pendiente: «al
  gusto», fracción no representable exactamente, unidad incompatible, mezcla de
  unidades o cantidad faltante.
- Etiquetas de porciones y conteos en singular y plural.

### Verificación

- `flutter analyze` sin incidencias y `flutter test` con 132 pruebas aprobadas.
- Controles de `tool/catalog` con el PDF de la cartera: 14 pruebas aprobadas y
  `build_app_catalog.py --check` sin diferencias.
- APK release `0.3.0+4` compilado y verificado: firma de depuración (esquema
  v2), manifiesto sin permiso `INTERNET`, assets JSON v2 empaquetados y
  `libsqlite3.so` en `arm64-v8a`, `armeabi-v7a` y `x86_64`.

## [0.2.1+3]

### Añadido

- Presentaciones comerciales offline definidas por el usuario por ingrediente:
  venta exacta por unidad canónica o paquete cerrado con cantidad canónica y
  precio MXN por paquete; no se inventan formatos ni precios.
- Persistencia en drift con esquema v5 (`purchase_presentations`) que conserva
  planes, inventario, precios y presentaciones previos tras migrar desde v4.
- Lista de compras con cantidad neta exacta separada de paquetes enteros por
  redondeo hacia arriba, excedente, costo real y total parcial si falta precio.
- Registro de compras que incorpora al inventario el excedente comprado en
  paquetes cerrados.
- Resumen gráfico coherente con el costo real de paquetes, excedente y precios
  faltantes; Ajustes permite editar la presentación por ingrediente.
- Pruebas de dominio con límites de redondeo, persistencia SQLite y migración
  v4→v5, y flujos de interfaz de compras, resumen y ajustes.
- Optimizador offline determinista en `packages/optimizer` (Dart puro) que
  compara alternativas concretas del catálogo y variantes por costo MXN
  parcial, inventario, faltantes, tiempo disponible y sobrantes, con
  prioridades configurables, vetos y desempates estables; no inventa datos
  ausentes.
- Preferencias persistentes de optimización en Ajustes (orden de prioridades,
  ingredientes vetados y preferidos, comensales predeterminados) con migración
  drift v6 que preserva el presupuesto y los datos previos.
- Propuestas explicables en Resumen con métricas antes/después, comparación
  honesta ante precios o tiempos ausentes, aceptación confirmada o descarte
  sin modificar el plan.
- Pruebas de determinismo, precios ausentes, integración de dominio,
  persistencia y flujos de interfaz del optimizador y preferencias.
- Prueba de migración v5→v6 que conserva presupuesto y preferencias previas.

### Corregido

- La leyenda de existencias de porciones en Resumen se adapta a pantallas
  estrechas (320×568) sin desbordes; se añadió prueba de regresión de
  navegación y diálogos en ese ancho.

### Verificación

- `flutter analyze` sin incidencias y `flutter test` con 122 pruebas aprobadas.
- `dart analyze packages/optimizer` sin incidencias.
- Sin compilación de APK en este cambio.

## [0.2.0+2] - 2026-12-28

Primera versión del MVP personal offline para Android.

### Añadido

- Catálogo semilla local validado y versionado en JSON (`schema_version` 1,
  `catalog_version` 1): 14 ingredientes y 5 recetas documentadas (1,801 y
  4,187 bytes).
- Persistencia local SQLite con drift, migraciones incrementales v1–v4 y carga
  transaccional del catálogo; la aplicación funciona sin conexión.
- Dominio en Dart puro para cantidades decimales exactas, escalado,
  sustituciones manuales, variantes de receta, lotes preparados, porciones,
  movimientos, consumos y sobrantes reutilizables sin doble consumo.
- Interfaz Android con secciones Recetas, Resumen, Compras, Mi cocina y
  Ajustes; el Resumen incluye gráficos offline accesibles.
- Lista de compras con necesidad neta, descuento de inventario, total parcial
  cuando faltan precios, presupuesto MXN editable, precios personales y
  marcado o registro de compras.
- Tema culinario, ilustración original de despensa e icono launcher vectorial
  adaptativo original.
- 88 pruebas automatizadas de dominio, persistencia y flujos.

### Cambiado

- Versión de aplicación actualizada a `0.2.0+2`.

### Verificación

- `flutter analyze` sin incidencias y `flutter test` con 88 pruebas aprobadas.
- APK release compilado y verificado: firma de depuración (esquema v2),
  manifiesto, catálogo empaquetado y `libsqlite3.so` en `arm64-v8a`,
  `armeabi-v7a` y `x86_64`.

### Límites conocidos

- El catálogo es una muestra aprobada de 5 recetas y 14 ingredientes; no
  incluye la guía completa ni datos sin verificar.
- El catálogo no incluye presentaciones comerciales verificadas, precios de
  referencia ni equivalencias automáticas entre unidades. Los precios son
  personales por unidad canónica.
- Ajustes solo permite presupuesto y precios: no incluye ingredientes vetados
  o preferidos, comensales predeterminados, prioridades configurables ni
  sincronización remota.
- El optimizador (`packages/optimizer`) es un marcador sin implementación; el
  Resumen muestra sugerencias deterministas simples de inventario y sobrantes.
- La actualización remota de catálogo descrita en `SPEC.md` no está
  implementada; la aplicación opera solo con los assets locales empaquetados.
- La conservación se muestra desde `storage_suggestion` cuando está
  documentada o como «Conservación sin verificar»; no hay alertas de caducidad.
- No se verificó ejecución en dispositivo Android real. El APK release local
  está firmado con la clave de depuración y no está preparado para tienda.
- Sin cuentas, publicación en tienda, iOS, backend/API, publicidad,
  suscripciones ni IA.
