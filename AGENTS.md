# AGENTS.md — Despensa Semanal

Instrucciones operativas para Command Code y cualquier agente que trabaje en este repositorio.

## 1. Autoridad y alcance

1. `SPEC.md` define los requisitos funcionales y las reglas de negocio; `README.md` comunica el propósito general; este archivo gobierna el trabajo de agentes. Si hay contradicciones, repórtalas y solicita una decisión antes de implementar la parte afectada.
2. Ejecuta exclusivamente la tarea encomendada y sus pruebas necesarias. Anota mejoras adicionales como propuestas, sin implementarlas.
3. Examina primero el estado del árbol de trabajo (`git status --short`), la estructura pertinente y los archivos concretos de la tarea. Lee secciones relevantes de `SPEC.md`; evita reexploraciones extensas del repositorio.
4. No alteres archivos ajenos a la tarea ni sobrescribas cambios existentes. Si hay modificaciones concurrentes o un conflicto, detén la parte afectada e informa.

## 2. Permisos de Git y de infraestructura

- **Sin autorización expresa, no crear commits, ramas, tags, pushes, merges, pull requests ni releases.** Ningún agente puede modificar la rama remota `master` o su equivalente por iniciativa propia.
- No instalar dependencias, descargar herramientas, modificar Docker/Traefik, desplegar servicios, ejecutar migraciones sobre datos reales ni cambiar credenciales sin autorización para la operación concreta.
- No ejecutar comandos destructivos, limpiezas Docker o reseteos del repositorio. No leer, imprimir ni exfiltrar secretos, `.env`, claves de firma o datos personales.
- Las acciones de inspección y pruebas locales, no destructivas y pertinentes, están permitidas. Si una prueba necesita infraestructura externa, informa el requisito antes de ejecutarla.

## 3. Arquitectura aprobada para el MVP

- Flutter + Dart, Android primero; estado con Riverpod, persistencia local SQLite mediante drift.
- Modelos de dominio, cálculos de compras, porciones, sustituciones y optimizador en Dart puro, independientes de widgets, base de datos y red.
- Datos de catálogo mediante JSON local versionado y sincronización opcional desde archivos JSON estáticos publicados por Nginx detrás de Traefik. El cliente debe funcionar sin conexión.
- Planificación de preparaciones y consumos sin límites artificiales en cantidad de recetas, días, repeticiones o tipos de comidas.
- Sobrantes de preparaciones reutilizables como insumos de nuevas preparaciones, con trazabilidad y prevención de doble consumo.
- Sustitución manual editable de ingredientes desde el MVP; equivalencias automáticas solo con datos comprobados.
- Go, una API dinámica, administración remota, publicidad, suscripciones, cuentas, IA y publicación en tienda son decisiones posteriores; no introducirlas en tareas del MVP sin orden explícita.

## 4. Calidad de datos y contenido

- El material de partida es una guía mexicana de alimentación; representa una fuente de datos culinarios, sin afiliación ni aval del IMSS. No incorporar marca, logotipo o identidad institucional a la app.
- No copiar texto expresivo de recetas; redactar preparaciones propias. No inventar cantidades, rendimientos, equivalencias, precios, vida útil de alimentos ni datos nutricionales. Marcar los datos sin verificar como pendientes.
- La app planifica recetas, tiempo y compras; no hace recomendaciones médicas ni personalizadas de salud. No crear preferencias o clasificaciones por capacidad de masticación o textura.
- Identificadores y código en inglés; textos visibles al usuario en español. Usar unidades canónicas, identificadores estables, validaciones y pruebas deterministas.

## 5. Eficiencia de Command Code

- Deja a CMD la selección del modelo disponible según el plan GOAT. No forzar modelos Claude ni elegir modelos de pago adicionales.
- Ejecuta una tarea pequeña y comprobable a la vez. Utiliza búsquedas enfocadas, lectura de rangos pertinentes y pruebas del módulo afectado. Evita subagentes, exploraciones recursivas, generaciones masivas y salidas extensas sin necesidad.
- No regeneres archivos completos cuando un cambio localizado sea suficiente. No hagas refactorizaciones oportunistas.
- Muestra solo el resumen de pruebas, resultados relevantes y detalles de fallos. No vuelques logs completos ni documentos extensos en la conversación.

## 6. Verificación y entrega

- Ejecuta análisis estático y pruebas específicas que estén disponibles y sean pertinentes. Declara expresamente las verificaciones que faltan y el motivo.
- Un resultado con pruebas fallidas o criterios de aceptación pendientes se informa como **incompleto**.
- Al terminar reporta, brevemente: alcance implementado; archivos modificados; verificaciones ejecutadas y resultado; pendientes/bloqueos; estado final de `git status --short`.
- Conserva los cambios sin commit hasta que el propietario los revise y autorice lo contrario.
