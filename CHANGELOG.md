# Changelog

Todos los cambios relevantes de Despensa Semanal se documentan aquí.
El formato se basa en Keep a Changelog y las versiones usan `versión+compilación`.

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
