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

## Alcance de la primera versión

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

Fase M0: estructura mínima del proyecto Flutter para Android. El catálogo, el
dominio, la persistencia funcional y la interfaz definitiva aún no están
implementados. El contrato funcional vigente está en `SPEC.md` (versión 2.0).
