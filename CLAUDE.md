# AppFlujocaja — Guía de Arquitectura y Estado del Proyecto

Aplicación multiplataforma en **Flutter** (*mobile-first*, con soporte para Web y Escritorio) para gestionar un **flujo de caja personal proyectado con corte semanal estricto de lunes a domingo**.

---

## Decisiones cerradas (NO cambiar sin consultar al usuario)

- **Gestión de estado:** `flutter_riverpod` (`Notifier` / `AsyncNotifier`), **sin generación de código** (prohibido `riverpod_generator`, `freezed` y `build_runner`).
- **Persistencia:** Capa abstracta `CashFlowRepository`.
  - Fase 1: `InMemoryCashFlowRepository` inicializado con `MockSeedService`.
  - Fase 2: `HiveCashFlowRepository` con `hive_ce`.
  - Futuro: migrable a Supabase sin tocar UI ni providers.
- **Tabla matriz:** `two_dimensional_scrollables` (`TableView`) para scroll bidireccional con columna y filas fijas (no sincronizar scroll manualmente).
- **Dinero:** Todos los montos se almacenan como enteros en centavos (`int`), siempre positivos (el signo depende del tipo). Moneda y formato numérico: **`CAD` (`en_CA`, símbolo `CA$`)** con interfaz en español.
- **Fechas sin hora:** Toda fecha de negocio es solo fecha (año, mes, día), sin hora ni zona horaria. Para sumar o restar días usar **siempre** aritmética de calendario `DateTime(y, m, d + n)`. **Nunca** `Duration(days: n)` (evita bugs de DST).
- **Ciclo semanal con corte mensual:** Semanas de lunes a domingo **acotadas a los límites de cada mes calendario** (del día `1` al último día del mes). Si un mes no empieza en lunes o no termina en domingo, la primera y/o última semana se recortan al límite del mes (ej. Dic 2026: `01-06 Dic`, `07-13 Dic`, `14-20 Dic`, `21-27 Dic`, `28-31 Dic`; Ene 2027: `01-03 Ene`, `04-10 Ene`...).
- **"Mes de la matriz":** Corresponde estrictamente al mes calendario completo (`1` al `28/29/30/31`). La columna `Total Mes` y los presupuestos mensuales suman exactamente los movimientos de ese mes sin mezclar días de meses adyacentes.
- **Presupuestos semanales proporcionales:** En las semanas recortadas al límite del mes, el presupuesto semanal se prorratea por días (`presupuesto × días / 7`, redondeado al centavo; ej. `28-31 Dic` recibe 4/7). Lo calcula `ConceptModel.weeklyBudgetCentsFor(WeekRange)` y lo usan tanto el resaltado de la matriz como las alertas del dashboard.
- **Cuentas y Tarjeta de Crédito:** La Tarjeta de Crédito es una cuenta con saldo propio (deuda en negativo). Pagarla es una `transfer`. El saldo global es la suma de los saldos de todas las cuentas.
- **Transferencias:** Tienen cuenta origen y destino, sin categoría. No suman a Total Ingresos ni a Total Gastos y no alteran el saldo global. Se muestran en sección informativa aparte.
- **Recurrencias:** Generadas al vuelo por `RecurrenceEngine` para el rango consultado (sin persistir instancias). Ediciones/eliminaciones puntuales y marcar como Realizado guardan `RecurrenceException` por fecha original.
- **Corte de series ("esta y las siguientes"):** Al editar o eliminar desde una ocurrencia, la regla original se trunca (`endDate` = día previo al corte) o se reemplaza, y se borran sus excepciones con fecha original desde el corte. Las ocurrencias posteriores al corte que el usuario había adelantado a una fecha anterior al corte se convierten en movimientos únicos (`tx_<idExcepción>`), con los mismos valores visibles; el motor deja de recorrer la serie en `endDate`, así que si no se perderían. Si la regla nueva vuelve a generar su fecha original, esa fecha se marca `deleted` para no duplicar el movimiento. La ocurrencia sobre la que actúa el usuario nunca se conserva así.
- **Estados (`projected` / `actual`):** Marcar como Realizado modifica el mismo registro (o crea excepción `modified` con estado `actual` si proviene de una recurrencia), sin duplicar registros. Al editar "esta y las siguientes", el formulario propone el estado por defecto de la serie (no el de la ocurrencia elegida) y la ocurrencia editada conserva su propio estado mediante una excepción en la primera ocurrencia de la serie resultante.
- **Jerarquía de clasificación (3 niveles bajo Ingresos / Gastos):** `Macro-categoría → Categoría → Concepto` (decisión del usuario: sin nivel Subcategoría). Los movimientos (`income` / `expense`) y presupuestos opcionales se asocian al **Concepto**, con subtotales colapsables automáticos en Categoría y Macro-categoría, más selector rápido de nivel de agrupación en la matriz (`Macro / Cat. / Todo`).
- **Migración automática de esquemas:** Hive y `BackupService` (`schemaVersion: 5`) migran automáticamente respaldos y bases previas (v1: 2 niveles; v2: subcategorías bajo la Macro-categoría; v3/v4: 4 niveles) a 3 niveles con `LegacyHierarchyMigration`, preservando IDs de conceptos y movimientos: los Conceptos suben a la Categoría de su antigua Subcategoría (v1 y v2 crean la Categoría `cat_<idAntiguo>`), ordenados por Subcategoría y luego por Concepto; si dos Subcategorías tenían Conceptos con el mismo nombre se renombran `Nombre (Subcategoría)`, y los de una Subcategoría archivada quedan archivados. En Hive la migración usa `replaceAll` (segura ante cierres) y luego borra la caja `subcategories`. v4 agregó los planes mensuales (`monthPlans`, caja Hive `month_plans`); respaldos y bases v1–v3 se cargan sin planes.
- **Reemplazo completo seguro en Hive:** `HiveCashFlowRepository.replaceAll` (importar respaldo, limpiar movimientos, datos de demostración) guarda primero la instantánea completa en la caja `pending_replace`; si la app se cierra a mitad, `open()` termina el reemplazo desde esa copia antes de cualquier otra comprobación, en lugar de sembrar datos de demostración sobre los del usuario.
- **Plan vs real (línea base mensual):** `MonthPlanModel` (`plan_YYYY-MM`) es una foto por Concepto y tramo semanal de todos los movimientos del mes (proyectados y realizados, con recurrencias; sin transferencias ni fechas anteriores al inicio), calculada por `MonthPlanService.capture`. Se fija sola la primera vez que se abre la app en el mes (`CashFlowDataNotifier.build`) y el usuario puede volver a fijarla ("Volver a fijar el plan"); editar o confirmar movimientos no la cambia. Real = solo movimientos `actual`. Diferencia = Real − Plan, solo en tramos ya iniciados (`inicio <= hoy`); en gastos, positiva es desfavorable. La matriz tiene el selector `Proy. / Plan / Real / Dif.` (las filas fijas de saldos siguen mostrando la proyección) y el dashboard la tarjeta "Plan vs real" (por Macro-categoría y mayores desviaciones). "Limpiar movimientos" borra los planes.
- **Validación de respaldos:** `BackupService.parseBackupJson` rechaza respaldos con IDs duplicados (incluido más de un plan por mes), referencias rotas (cuentas, jerarquía, conceptos, recurrencias de las excepciones) o movimientos cuyo tipo no coincide con su Macro-categoría.
- **Versión de Flutter fija:** CI (`ci.yml`) y el despliegue (`deploy_web.yml`) usan **Flutter 3.32.8** (Dart 3.8.1), la misma versión con la que se genera `pubspec.lock` en local; con ella `flutter analyze` no da avisos. Subir de versión es una decisión explícita: actualizar ambos workflows y `pubspec.lock` a la vez. Pasar a Flutter ≥3.47 exige migrar `package:flutter/material.dart` a `material_ui` / `cupertino_ui` y `DropdownButtonFormField.value` a `initialValue`.
- **Seguimiento:** Este archivo (`CLAUDE.md`) mantiene el plan y estado de las fases.

---

## Arquitectura y estructura de carpetas (`lib/`)

- `core/utils/week_calculator.dart`: aritmética de fechas sin hora, lunes-domingo y semanas por "mes de la matriz".
- `core/utils/money.dart`: conversión y formato de centavos en `CAD` (`en_CA`).
- `models/`: modelos inmutables con `toJson` / `fromJson` manuales:
  - `account_model.dart`
  - `macro_category_model.dart`
  - `category_model.dart`
  - `concept_model.dart`
  - `transaction_model.dart`
  - `recurring_rule_model.dart`
  - `recurrence_exception_model.dart`
  - `app_settings_model.dart` (fecha de inicio normalizada a lunes y umbral mínimo de alerta)
  - `month_plan_model.dart` (foto del plan mensual para plan vs real)
- `repositories/`: interfaz `CashFlowRepository` e implementaciones (`InMemoryCashFlowRepository`, y en Fase 2 `HiveCashFlowRepository`).
- `services/`:
  - `mock_seed_service.dart`
  - `recurrence_engine.dart`
  - `balance_calculator.dart` (función pura de cálculo y arrastre continuo de saldos)
  - `backup_service.dart` (Fase 5)
  - `month_plan_service.dart` (captura del plan mensual)
  - `legacy_hierarchy_migration.dart` (paso de esquemas anteriores a 3 niveles)
- `providers/`: estado de la aplicación con `flutter_riverpod` (`Notifier` / `AsyncNotifier`).
- `ui/screens/`: `cashflow_matrix_screen.dart` (Fase 1), `settings_screen.dart` (Fase 2), `categories_screen.dart` (Fase 3), `dashboard_screen.dart` (Fase 4).
- `ui/widgets/`: tabla matriz (`TableView`), modal/dialog de detalle de celda y formulario de registro rápido.

---

## Reglas de negocio resumidas

1. **Fecha de inicio:** Configurable, normalizada al inicio de su tramo semanal dentro del mes (lunes o día `1` del mes). Los saldos iniciales de cada cuenta corresponden al inicio de esa semana. No se admiten movimientos anteriores a esa semana.
2. **Arrastre continuo (rollover):** `Saldo Final(N) = Saldo Inicial(N) + Ingresos(N) − Gastos(N)`. `Saldo Inicial(N+1) = Saldo Final(N)` sin cortes entre meses ni años.
3. **Tipos de movimiento:** `income` y `expense` deducen su tipo de la Macro-categoría raíz de su Concepto (`Macro-categoría → Categoría → Concepto`). `transfer` solo requiere cuentas origen/destino distintas.
4. **Recurrencias:** `Única`, `Semanal`, `Cada 14 días (biweekly)`, `Quincenal fijo (2 veces al mes)` (dos días fijos del mes, ej. 1 y 15 o 15 y 30/fin de mes), `Mensual` (día fijo; si no existe en el mes, último día del mes) y `Cada X días`. Con fin opcional por fecha o cantidad de repeticiones.
5. **Alertas:** Saldo Final por debajo del umbral mínimo configurable (default `0`) en rojo suave; conceptos sobre presupuesto en ámbar (Fase 4); proyectados con fecha anterior a hoy señalados como pendientes de confirmar.

---

## Plan de ejecución por fases

| Fase | Alcance | Estado |
| --- | --- | --- |
| **Fase 1** | Proyecto base, modelos, `WeekCalculator`, `RecurrenceEngine`, cálculo de saldos, `MockSeedService`, tabla matriz funcional con modal de detalle (solo lectura y `+ Agregar aquí` en memoria) y pruebas unitarias. | **Completada** |
| **Fase 2** | Persistencia con `hive_ce` (`HiveCashFlowRepository`) y pantalla de configuración (fecha de inicio, saldos iniciales por cuenta, umbral de alerta). | **Completada** |
| **Fase 3** | CRUD completo de jerarquía (hoy de 3 niveles: `Macro-categorías → Categorías → Conceptos`) con agrupación rápida en matriz, marcar como Realizado, edición y eliminación de movimientos, y edición/eliminación de recurrencias ("solo esta" / "esta y las siguientes"). | **Completada** |
| **Fase 4** | Dashboard con gráficos (`fl_chart`), alertas de presupuesto y proyectados vencidos. | **Completada** |
| **Fase 5** | Exportar e importar respaldo completo en JSON con `schemaVersion` y confirmación previa. | **Completada** |
| **Fase 6** | Plan vs real: foto mensual del plan, selector Proyectado / Plan / Real / Diferencia en la matriz y tarjeta en el dashboard. | **Completada** |
