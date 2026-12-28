# Despensa Semanal

## Propósito

Despensa Semanal es una aplicación generalista para elegir recetas, organizar
sesiones de cocina, repartir preparaciones en consumos y generar listas de
compras que aprovechen el inventario y los sobrantes. Optimiza tiempo,
presupuesto y desperdicio según preferencias configurables. La persona decide
libremente cuánto cocinar, cuándo y cuántas veces consumir una preparación.

## Cómo funciona

1. La aplicación parte de un catálogo normalizado de ingredientes y recetas,
   con cantidades canónicas, variantes reutilizables y sustituciones manuales
   de ingredientes y cantidades.
2. La persona planifica sin límites artificiales de recetas, días,
   repeticiones o tipos de comida: programa sesiones de cocina por lotes con
   cantidades escalables, registra las porciones producidas y las reparte
   entre comensales y consumos.
3. Las preparaciones se consultan en dos vistas complementarias de los mismos
   datos: calendario de consumos y existencias por preparación y porción.
   Los sobrantes pueden reutilizarse como insumo de recetas nuevas
   (**recalentado**), con trazabilidad y sin doble consumo.
4. La lista de compras es exacta y consolidada: suma lo necesario para las
   preparaciones, descuenta el inventario disponible y las porciones
   aprovechables, propone presentaciones comerciales solo cuando están
   verificadas y permite editar precios en MXN. Si faltan precios, muestra un
   total parcial sin afirmar cumplimiento del presupuesto.
5. El optimizador es opcional: propone cambios explicables (gasto, tiempo,
   ingredientes a comprar, aprovechamiento de inventario y sobrantes) que la
   persona acepta o descarta. La planificación manual está siempre disponible
   y el optimizador nunca modifica la selección sin aprobación.

## Principios

- **La realidad manda.** El presupuesto, el inventario, las existencias
  preparadas y las preferencias son datos de entrada; la aplicación se adapta
  a ellos, no al revés.
- **Cada sugerencia se explica.** Ningún cambio se propone sin indicar qué se
  gana con él. Las métricas tienen definiciones y unidades explícitas.
- **Datos locales primero.** La aplicación funciona sin cuenta ni conexión:
  inventario, planes, variantes, precios personales y movimientos viven en el
  teléfono. La actualización de catálogos es opcional.
- **Información, no diagnóstico.** Las recetas provienen de una guía mexicana
  de alimentación como referencia documental, sin afiliación ni aval
  institucional. La aplicación es una herramienta de planificación; no
  sustituye la atención de un profesional de la salud ni emite
  recomendaciones médicas.

## Alcance previsto del MVP

La versión 0.3.0+4 cubre solo la parte indicada en **Estado**; esta lista
describe el alcance objetivo y no funcionalidad ya entregada.

- Catálogo de ingredientes y recetas normalizado, con etiquetas y filtros
  culinarios documentados.
- Preparaciones por lotes, porciones disponibles, consumos planificados y
  reutilización de sobrantes como insumo.
- Inventario de ingredientes y existencias de preparaciones, con movimientos
  de entrada, consumo, ajuste y merma.
- Sustituciones manuales editables y variantes de receta reutilizables.
- Lista de compras exacta con presentaciones comerciales verificadas, precios
  editables en MXN y presupuesto configurable.
- Preferencias y prioridades configurables; sugerencias explicables con
  aceptación explícita.
- Datos semilla en JSON local versionado y actualización opcional desde JSON
  estático HTTPS, con operación offline.

Quedan fuera de la primera versión: cuentas y sincronización entre usuarios o
dispositivos, compras en línea, publicidad y suscripciones, generación o
modificación mediante IA, API dinámica y panel remoto, recomendaciones de
salud, clasificación por textura o capacidad de mordida, publicación en
tienda y versión iOS.

## Tecnología

Flutter y Dart, orientado primero a Android. Estado con Riverpod, persistencia
local en SQLite mediante drift y dominio/optimización en Dart puro,
independiente de Flutter, la base de datos y la red.

## Estado

Versión **0.3.0+4** en la rama `feature/offline-mvp`: MVP personal offline
para Android. El contrato funcional vigente está en `SPEC.md` (versión 2.0) y
los cambios de esta versión en `CHANGELOG.md`. El esquema SQLite vigente es v7
y se documenta en `docs/offline_catalog_api.md`.

Implementado y probado localmente:

- Catálogo semilla local validado (`schema_version` 1, `catalog_version` 2):
  136 ingredientes (14 originales aprobados sin cambios + 122 ampliados) y 36
  recetas operativas (5 originales aprobadas + 31 pendientes de revisión
  culinaria) en JSON empaquetado, más índice documental de 306 fichas (88
  platillos, 185 ingredientes, 21 preparaciones y 12 bebidas).
- Persistencia local SQLite con drift, migraciones incrementales v1–v7 y carga
  transaccional del catálogo y del índice documental; operación sin conexión.
- Cartera offline en Recetas: búsqueda sin acentos y por alias, filtros por
  tipo de ficha y por disponibilidad (calculable o pendiente), ficha con
  cantidades originales, estados documentales, páginas y motivos legibles;
  permite abrir recetas operativas o añadirlas al plan sin duplicar.
- Recetas, variantes reutilizables y sustituciones manuales; planificación
  libre de lotes, porciones, calendario de consumos, inventario con
  movimientos y reutilización de sobrantes sin doble consumo.
- Resumen offline con gráficos accesibles, existencias de porciones, próximos
  consumos y sugerencias deterministas simples de inventario y sobrantes.
- Lista de compras con necesidad neta, descuento de inventario, total parcial
  sin precios completos, presupuesto MXN editable, precios personales por
  unidad canónica y presentaciones comerciales definidas por la persona
  (venta exacta o paquete cerrado con excedente al inventario).
- Ajustes con presupuesto, presentaciones, precios, prioridades del
  optimizador, ingredientes vetados o preferidos y comensales predeterminados,
  persistidos en el esquema v7.
- Optimizador offline determinista en `packages/optimizer` con propuestas
  explicables antes/después, aceptación confirmada o descarte sin modificar el
  plan.
- Tema culinario, ilustración original e icono launcher vectorial adaptativo
  original; 132 pruebas automatizadas aprobadas y `flutter analyze` limpio.

Límites conocidos de esta versión:

- De los 88 platillos de la guía, 32 son planificables y generan las 36 recetas
  operativas; los 56 restantes son solo documentales y conservan su motivo
  trazado: «al gusto», fracción no representable exactamente, unidad
  incompatible, mezcla de unidades o cantidad faltante. Las 31 recetas
  ampliadas están pendientes de revisión culinaria y del propietario.
- No incluye presentaciones comerciales verificadas, precios de referencia ni
  equivalencias automáticas entre unidades.
- No hay sincronización remota de catálogo: la aplicación usa únicamente los
  assets JSON locales empaquetados.
- El optimizador offline (`packages/optimizer`) es determinista y acotado:
  compara alternativas locales según prioridades configurables y muestra
  incertidumbre cuando faltan precios o tiempos. La búsqueda compleja y las
  mediciones de rendimiento en dispositivo real quedan pendientes.
- La conservación se muestra desde `storage_suggestion` cuando está
  documentada o como «Conservación sin verificar»; no hay alertas de caducidad.
- No se verificó ejecución en dispositivo físico Android; el APK release local
  está firmado con clave de depuración y no está preparado para tienda.
- Cuentas, backend/API, iOS, publicación en tienda, publicidad, suscripciones
  e IA permanecen fuera de esta versión.
