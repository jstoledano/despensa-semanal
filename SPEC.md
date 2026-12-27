# SPEC.md — Despensa Semanal

**Versión:** 2.0 — 2026-12-27  
**Repositorio:** `jstoledano/despensa-semanal`  
**Estado:** contrato funcional del MVP personal; sujeto a cambios explícitamente aprobados por el propietario.

## 1. Propósito y límites

Despensa Semanal es una aplicación generalista para elegir recetas, organizar sesiones de cocina, repartir preparaciones en consumos y generar listas de compras que aprovechen inventario y sobrantes. Optimiza tiempo, presupuesto y desperdicio con preferencias configurables. El usuario decide libremente cuánto cocinar, cuándo y cuántas veces consumir una preparación.

La cartera mexicana de alimentación aportada al proyecto sirve como **referencia documental de ingredientes, cantidades y preparaciones**. Sus raciones son referencias de origen, no límites de consumo ni prescripciones. La app es independiente del IMSS; no implica afiliación, aprobación o patrocinio, no utiliza identidad institucional y no emite recomendaciones de salud. El catálogo publicable contendrá datos culinarios verificados y redacciones propias. Las cuestiones de derechos de autor y atribución se revisarán antes de publicar contenido derivado; no se presume autorización para reproducir textos o diseños.

### Incluido en el MVP personal

- Catálogo de ingredientes y recetas normalizados, inicialmente de tamaño reducido, ampliable sin rediseñar la app.
- Búsqueda y filtros por técnicas culinarias, tiempo, dificultad, costo estimado y etiquetas documentadas.
- Preparaciones por lotes, cantidades escalables y número de comensales configurable por preparación o consumo.
- Consumos planificados libremente y dos vistas complementarias: calendario y preparaciones/porciones disponibles.
- Inventario de ingredientes y existencias de preparaciones sobrantes, que pueden utilizarse como ingredientes de recetas nuevas (**recalentado**).
- Sustituciones manuales de ingredientes, cantidades editables, variantes de receta reutilizables y reglas sugeridas solo cuando estén verificadas.
- Lista de compras exacta, consolidada, descontando existencias disponibles, con propuesta opcional de presentaciones comerciales y precios editables en MXN.
- Preferencias, presupuesto y objetivos de optimización configurables; sugerencias explicables y aceptadas por el usuario.
- Datos semilla y actualización opcional de catálogos desde JSON estático versionado; operación offline.

### Fuera del MVP personal

Cuentas y sincronización entre usuarios o dispositivos; compras en línea; publicidad y suscripciones; generación o modificación mediante IA; API dinámica y panel remoto; diagnóstico o consejo de salud; clasificación por textura o capacidad de mordida; publicación pública en Google Play; versión iOS inicial.

La arquitectura evitará bloqueos innecesarios para incorporar estas funciones después, sin implementarlas anticipadamente.

## 2. Stack y despliegue

| Componente | Decisión MVP |
|---|---|
| Cliente | Flutter/Dart; Android primero |
| Estado | Riverpod |
| Persistencia local | SQLite mediante drift |
| Dominio y optimización | Dart puro, independiente de Flutter, SQLite y HTTP |
| Catálogos iniciales | JSON empaquetado en `assets/data/` |
| Actualización remota opcional | JSON estático HTTPS servido por Nginx, detrás del Traefik existente |
| Servidor de aplicación Go/Python | Diferido hasta que exista un caso de uso dinámico comprobado |

No es necesario desplegar un nuevo contenedor para comenzar el MVP. Las pruebas se realizan primero localmente. Toda incorporación a la VPS requiere autorización explícita, plan de almacenamiento, límites de recursos y procedimiento de reversión. La medición inicial indica 2 vCPU ARM64, aproximadamente 11 GiB RAM y 12 GB libres en el disco raíz; son datos puntuales, no garantía de capacidad bajo carga.

## 3. Entidades de dominio

Cada entidad lleva un identificador estable. Persistir cantidades numéricas decimales sin redondeos prematuros; fijar reglas de precisión y usar representación decimal segura para dinero.

### 3.1 Ingrediente y presentación de compra

`Ingredient`: `id`, `name`, `category`, `canonical_unit` (`g`, `ml`, `piece`), aliases y etiquetas opcionales. Sin duplicados por sinónimos; las conversiones entre masa, volumen y pieza requieren un factor **específico y validado** del ingrediente.

`PurchaseOption`: `id`, `ingredient_id`, `label`, cantidad/unidad canónica equivalente, incremento mínimo o formato cerrado, precio opcional, origen y estado de validación. Ejemplos de etiquetas: «1/4 kg», «paquete de 500 g», «pieza». «Media pechuga» solo puede ofrecerse si se documenta un peso estimado y se indica que es aproximado.

### 3.2 Receta y variante

`Recipe`: `id`, nombre, instrucciones redactadas, rendimiento de referencia (`base_servings` y, si se conoce, `yield_quantity`/`yield_unit`), ingredientes con cantidad canónica, fuente interna de trazabilidad y metadatos culinarios. Las cantidades de los ingredientes deben provenir de la receta concreta, **no** de una equivalencia de grupo alimentario salvo que esa sea expresamente la cantidad documentada de la receta.

Metadatos opcionales: `active_minutes`, `total_minutes`, `difficulty`, técnicas (`baked`, `steamed`, `fried`...), equipo requerido, etiquetas de ocasión o uso, sugerencia de conservación documentada. La ausencia de datos se representa como desconocida. El costo se deriva de ingredientes, cantidades y precios; no se fija como atributo inmutable.

`RecipeVariant`: receta base más reemplazos explícitos `{source_ingredient_id, target_ingredient_id, quantity, unit}` y ajustes de preparación. Se preserva el original, y una variante puede guardarse y reutilizarse.

### 3.3 Preparación, porciones y consumos

`Batch`: referencia a receta/variante, multiplicador o cantidad objetivo, fecha prevista/real de cocina, rendimiento previsto/real si se conoce, número de porciones producidas, cantidad inicial, unidad y costo estimado. Cantidades calculadas a partir de la receta y del factor de escala. Si el rendimiento en gramos no está validado, la distribución se expresa en porciones, sin inventar pesos finales.

`PortionLot`: stock disponible de una preparación concreta, cantidad/unidad, fecha de elaboración, ubicación (`fridge`, `freezer`, `other`) y estados; admite transferencias entre ubicaciones. Se registran movimientos de entrada, consumo, ajuste, merma y uso como ingrediente, con origen identificable y saldo nunca negativo.

`MealAssignment`: fecha, etiqueta editable de comida o franja horaria opcional, preparación/porción asignada y cantidad destinada a uno o varios comensales. Puede repetirse cualquier receta o preparación tantas veces como permitan sus cantidades, sin un máximo artificial de platos ni una estructura obligatoria de desayuno/comida/cena.

Los horarios y días previstos para cocinar son informativos y editables; cambiar o incumplir un día planificado no genera sanciones ni efectos ocultos.

### 3.4 Inventario, precios y preferencias

`PantryStock`: ingrediente, cantidad canónica disponible, ubicación y movimientos; `PortionLot` registra por separado el stock de comida ya preparada.

`Price`: ingrediente o presentación, MXN, cantidad/unidad de referencia, fuente (`user` o `reference`), fecha. El precio personal prevalece sobre el de referencia y sobrevive a actualizaciones del catálogo.

`Preferences`: presupuesto opcional, ingredientes preferidos o vetados, número predeterminado de comensales, días/tiempo disponible para cocinar y orden de prioridades elegido por la persona. Ningún valor predeterminado impone límites de planificación.

`Plan`: intervalo flexible de fechas (vista semanal por defecto), lotes/preparaciones y asignaciones; propuestas de compra y métricas son resultados derivados y recalculables.

## 4. Invariantes y cálculos

1. **Escalado:** `required_amount = recipe_amount × batch_multiplier`. El multiplicador puede resultar de `consumptions × diners / base_servings`, siempre que las cantidades documentadas correspondan a esas porciones. Los lotes pueden utilizar escalas fraccionarias positivas. Toda aproximación de rendimiento se señala.
2. **Saldos:** una porción asignada, consumida o utilizada en otro platillo debe identificarse una sola vez. El stock disponible se calcula desde movimientos, sin permitir saldos negativos ni descontar dos veces un mismo recurso.
3. **Recalentado:** una receta puede aceptar como insumo una porción de otro lote preparado (`prepared_batch` + cantidad). Los ingredientes de la receta origen ya fueron comprados/contabilizados; solo se agregan al cálculo los insumos adicionales requeridos. Impedir dependencias circulares entre preparaciones.
4. **Planeado vs. realizado:** una asignación futura reserva cantidad; consumir, cocinar efectivamente, desechar o cancelar modifica los saldos conforme a eventos explícitos. Las reservas no se confunden con consumos físicos.
5. **Compras:** sumar insumos por preparar, incluidos ingredientes de variantes, restar existencias de ingredientes efectivamente disponibles y porciones aprovechables, y expresar `max(0, need - available)` por ingrediente. Distinguir ingredientes ya consumidos por lotes existentes de ingredientes requeridos para lotes nuevos.
6. **Presentación comercial:** conservar cantidad neta exacta (`360 g`) y mostrar sugerencia comercial separada (`375 g`) únicamente con reglas del catálogo verificadas. Redondear hacia arriba cuando sea necesario comprar formatos cerrados. Permitir compra por peso exacto cuando la tienda la admita. Los excedentes de compra vuelven al inventario cuando se registran como comprados.
7. **Precios:** sumar sobre las cantidades o presentaciones realmente adquiribles, según la opción elegida. Si faltan precios, mostrar total **parcial** y `budget_status = unknown`; no afirmar cumplimiento de presupuesto.
8. **Sustitución manual:** el usuario puede elegir otro ingrediente y editar cantidades; ajustar costo y compras. La app advierte cuando no existe equivalencia culinaria verificada. No declarar igualdad nutricional ni conversión 1:1 sin soporte.
9. **Conservación:** fechas y ubicación apoyan advertencias y filtros, sobre la base de reglas documentadas por preparación; ante información ausente, indicar «conservación sin verificar». No asumir que todos los platillos duran siete días refrigerados.
10. **Determinismo:** idénticas entradas y catálogos producen idénticos resultados, con reglas de desempate explícitas.

Ejemplos obligatorios de prueba: receta con 60 g de pollo por porción, tres consumos para dos personas = 360 g netos; propuesta comercial de 375 g solo con presentación registrada. Lasaña de 2.5 kg repartida en cinco consumos de 500 g, siempre que el rendimiento real permita registrar 2.5 kg. Reutilización de 300 g de comida preparada como insumo de otra receta sin volver a comprar sus ingredientes originales.

## 5. Optimizador y sugerencias

El usuario puede planificar manualmente sin que el optimizador cambie su selección. La optimización asistida es optativa y debe presentar cambios explicables que requieren aceptación.

Restricciones duras: cantidades y saldos no negativos; sustituciones aplicadas coherentes; ingredientes vetados sin alternativa válida excluidos de sugerencias automáticas. Presupuesto y tiempo se tratan según prioridades configuradas; cuando falten precios o duraciones, mostrar incertidumbre y evitar clasificaciones engañosas.

Objetivos configurables: gasto estimado, tiempo activo de cocina, tiempo total, número de ingredientes que comprar, aprovechamiento de inventario y sobrantes, repeticiones/variedad y preferencias. Se utiliza comparación determinista por prioridades configuradas, con desempates estables, en vez de pesos arbitrarios que puedan vulnerar restricciones. Las métricas tienen definiciones y unidades explícitas; el usuario ve por qué se propone cada cambio.

La búsqueda debe ser acotada y adecuada al dispositivo. Implementar primero evaluaciones y sugerencias locales con pruebas fijas; optimizaciones complejas, planificación simultánea de tareas y promesas de rendimiento se validarán posteriormente con mediciones reales.

## 6. Interfaz del MVP

- **Plan:** dos vistas de los mismos datos, calendario de consumos y existencias/preparaciones por lote; permite libre asignación, repetición, edición y eliminación.
- **Recetas:** búsqueda, filtros culinarios, detalle, variantes y sustituciones manuales.
- **Cocinar:** programación flexible de sesiones, escalado de cantidades, registro de producción, sobrantes, refrigeración y congelación.
- **Compras:** necesidad neta, alternativa comercial sugerida, costo completo o parcial, agrupación y marcado de compras.
- **Mi cocina:** inventario crudo y lotes preparados, ajustes y uso de sobrantes para nuevas recetas.
- **Ajustes:** presupuesto, precios, preferencias, comensales predeterminados, prioridades y sincronización.

Las pantallas pueden agruparse en navegación más compacta durante la implementación, siempre que todas las funciones estén accesibles. Primera apertura funcional con datos semilla; sin cuenta ni configuración obligatoria.

## 7. Datos y sincronización

Datos iniciales en `assets/data/`, en JSON con `schema_version`, `catalog_version`, identificadores estables y reglas de validación. El catálogo debe contener ingredientes, recetas, opciones comerciales y precios de referencia como entidades separadas. Mantener procedencia interna de cada dato para revisión del autor, sin presentar aval institucional en la interfaz.

Servidor inicial: archivos JSON públicos de solo lectura en HTTPS (Nginx/Traefik). La app descarga opcionalmente, verifica código HTTP, formato, versión de esquema, versión monotónica, integridad y referencias cruzadas, y aplica los datos en transacción atómica. Ante error, conserva el catálogo conocido y permite trabajar offline. Nunca sobrescribir inventario, planes, variantes, precios personales ni movimientos del usuario.

La publicación de catálogos es una operación administrada fuera de la app. No desplegar nuevas imágenes o servicios hasta aprobación expresa. Cualquier API Go u otro backend se evaluará como proyecto separado cuando existan necesidades dinámicas concretas.

## 8. Calidad, seguridad y límites comerciales

- Sin recopilar identificadores oficiales ni información sensible. Sin analítica o publicidad de terceros en el MVP.
- Validar entradas de datos locales y remotos; manejar archivos inválidos, conversiones de unidades desconocidas, precios ausentes, falta de conectividad y almacenamiento insuficiente.
- Diseñar límites internos razonables para prevenir bloqueos o desbordamientos por entradas extremas, sin imponer restricciones funcionales arbitrarias sobre cantidad de recetas o comidas.
- No incluir credenciales ni llaves de firma en Git. Pruebas que no toquen servicios de producción.
- Monetización futura: anuncios discretos, suscripciones y recetas asistidas por IA, condicionadas a medición de costos, cumplimiento de políticas y decisión expresa del propietario. La lógica esencial de planificación y sustitución manual permanece en la oferta gratuita prevista.
- Requisitos y tarifas de Google Play se verificarán cuando se prepare la publicación; ninguna cifra o política comercial futura se trata como constante técnica.

## 9. Fases de implementación y aceptación

### M0 — Contratos y muestra validada

Estructura de proyecto, esquemas/validadores de catálogos, muestra pequeña de recetas e ingredientes con datos verificables y pruebas. El autor aprueba explícitamente las cantidades documentales y la reescritura culinaria. **No exige extraer toda la guía** antes de probar el núcleo.

### M1 — Dominio y lista de compras

Modelos puros de receta, ingrediente, variante, lote, consumo, movimientos de inventario y compras. Pruebas del escalado, varias personas, repetición, redondeo opcional, ausencia de precios y sustituciones.

### M2 — Preparaciones y recalentado

Persistencia local, reserva/consumo/ajuste de porciones, reutilización de sobrantes y prevención de doble conteo. Pruebas para saldos, dependencias circulares y transición entre semanas.

### M3 — Cliente Android utilizable

Vistas de recetas, plan, preparación, cocina, compras y ajustes; persistencia y flujo manual extremo a extremo verificados en Android real cuando esté disponible.

### M4 — Asistencia y actualización de datos

Sugerencias deterministas por prioridades, filtros, catálogo remoto con validación, funcionamiento offline y controles básicos de conservación. Pruebas de regresión y evaluación de tiempo de respuesta en dispositivo real.

### M5 — Pruebas externas y publicación futura

Posterior a la aprobación del MVP personal. Incluye pruebas con usuarios, privacidad, ficha de tienda, requisitos vigentes, distribución y eventual monetización. Fuera del objetivo de implementación del ciclo inicial de CMD.

Cada fase puede subdividirse en tareas pequeñas con alcance y aceptación verificables. Un milestone queda completo únicamente cuando pasan las pruebas correspondientes y el propietario valida los criterios aplicables.

## 10. Protocolo de agentes y control de cambios

- `AGENTS.md` gobierna permisos, costo de tokens, inspección, pruebas y entregas.
- Cada tarea debe indicar el apartado de este SPEC, archivos previstos y condiciones de aceptación. No ampliar alcance.
- Si falta un dato documental o una regla crucial, registrar la duda y mantener bloqueada únicamente esa parte; continuar con componentes independientes cuando resulte seguro.
- Los cambios del SPEC requieren autorización del propietario, justificación y anotación en el registro de cambios. No generar commits, pushes ni merges sin autorización.

## 11. Registro de decisiones

- **2026-12-27, v1.0:** especificación inicial de siete recetas por semana.
- **2026-12-27, v2.0:** planificación libre de recetas, lotes y comidas; porciones para múltiples personas; recalentado como insumo; sustituciones manuales; catálogo mexicano y presentaciones comerciales; objetivos configurables; JSON remoto estático en VPS; Go/API y monetización diferidos; exclusión explícita de clasificaciones por textura y funciones médicas.
