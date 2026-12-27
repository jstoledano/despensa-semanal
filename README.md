# Despensa Semanal

## Propósito

Despensa Semanal es una aplicación móvil que planifica la alimentación de una
semana y convierte esa planificación en una lista de compras optimizada.

La aplicación parte de una colección de recetas saludables y de las
condiciones reales de cada persona: su presupuesto semanal, los ingredientes
que ya tiene en el refrigerador y la alacena, los alimentos que prefiere y
los que no consume. Con esa información, la aplicación propone una selección
de siete recetas para la semana y calcula con precisión qué ingredientes
deben comprarse y en qué cantidades.

## El problema que resuelve

Comprar la despensa de la semana suele hacerse sin un plan cerrado. El
resultado habitual es gastar de más, comprar ingredientes que se usan una
sola vez y se echan a perder, repetir los mismos platillos y descubrir a
media semana que falta algo o que sobra comida.

Despensa Semanal ataca ese problema en su origen: la decisión de qué cocinar
se toma junto con la decisión de qué comprar, y ambas se optimizan como un
solo problema.

## Cómo funciona

1. La persona configura su presupuesto semanal, registra lo que ya tiene en
   casa, marca sus ingredientes favoritos y los que no consume, y mantiene
   una lista de precios de referencia.
2. La aplicación evalúa combinaciones de recetas y las puntúa según el costo
   total, la cantidad de ingredientes distintos que habría que comprar, el
   aprovechamiento de lo que ya hay en casa y el respeto a las preferencias
   declaradas.
3. Cuando una combinación puede mejorarse, la aplicación sugiere cambios
   concretos y explica el motivo: sustituir una receta por otra que reutilice
   un ingrediente ya comprado, cambiar un ingrediente vetado por una
   alternativa equivalente, o ajustar la selección para entrar en el
   presupuesto.
4. El resultado final es un plan semanal de siete recetas y una lista de
   compras con cantidades, de la que ya se descontó todo lo que la persona
   tenía en casa.

## Principios

- **La realidad manda.** El presupuesto, el inventario y las preferencias de
  la persona son datos de entrada, no adornos. La aplicación se adapta a
  ellos, no al revés.
- **Cada sugerencia se explica.** Ningún cambio se propone sin decir qué se
  gana con él: menos gasto, menos ingredientes, menos desperdicio.
- **Datos locales primero.** En su primera versión, la aplicación funciona
  sin cuenta de usuario y sin servidor: recetas, precios, inventario y
  preferencias viven en el teléfono.
- **Información, no diagnóstico.** Las recetas provienen de una guía pública
  de alimentación saludable. La aplicación es una herramienta de
  planificación; no sustituye la atención ni el consejo de un profesional
  de la salud.

## Alcance de la primera versión

- Colección inicial de recetas con ingredientes y cantidades normalizadas.
- Selección manual o propuesta automática de siete recetas semanales.
- Lista de compras con cantidades, descontando refrigerador y alacena.
- Optimización por presupuesto, reutilización de ingredientes y preferencias,
  con sustituciones equivalentes para ingredientes vetados.
- Lista de precios editable por la persona.

Quedan fuera de la primera versión las cuentas de usuario, la sincronización
entre dispositivos, la compra en línea y cualquier función de seguimiento
médico.

## Tecnología

Flutter y Dart, con datos locales en SQLite. La aplicación se desarrolla
primero para Android.

## Estado

Proyecto en planeación. La especificación técnica completa se publicará en
`SPEC.md`.
