import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/month_plan_model.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';
import '../repositories/cash_flow_repository.dart';
import '../repositories/in_memory_cash_flow_repository.dart';
import '../services/balance_calculator.dart';
import '../services/mock_seed_service.dart';
import '../services/month_plan_service.dart';
import '../services/recurrence_engine.dart';

/// Par (año, mes) del "mes de la matriz" seleccionado.
class MatrixMonth {
  const MatrixMonth({required this.year, required this.month});

  final int year;
  final int month;

  String get title => WeekCalculator.formatMatrixMonthTitle(year, month);

  MatrixMonth previous() {
    if (month == 1) {
      return MatrixMonth(year: year - 1, month: 12);
    }
    return MatrixMonth(year: year, month: month - 1);
  }

  MatrixMonth next() {
    if (month == 12) {
      return MatrixMonth(year: year + 1, month: 1);
    }
    return MatrixMonth(year: year, month: month + 1);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MatrixMonth && other.year == year && other.month == month;
  }

  @override
  int get hashCode => Object.hash(year, month);
}

/// Proveedor del repositorio de persistencia.
/// En producción se inyecta `HiveCashFlowRepository` desde `main.dart`.
/// Mantiene `InMemoryCashFlowRepository` como fallback para pruebas aisladas.
final cashFlowRepositoryProvider = Provider<CashFlowRepository>((ref) {
  return InMemoryCashFlowRepository(
    initialData: MockSeedService.createSeedData(),
  );
});

final recurrenceEngineProvider = Provider<RecurrenceEngine>((ref) {
  return const RecurrenceEngine();
});

/// Fecha "hoy" inyectable para pruebas deterministas.
final todayProvider = Provider<DateTime>((ref) => WeekCalculator.today());

class SelectedMatrixMonthNotifier extends Notifier<MatrixMonth> {
  @override
  MatrixMonth build() {
    final today = ref.read(todayProvider);
    final initial = WeekCalculator.matrixMonthForDate(today);
    return MatrixMonth(year: initial.year, month: initial.month);
  }

  void previousMonth() => state = state.previous();

  void nextMonth() => state = state.next();

  void goToToday() {
    final today = ref.read(todayProvider);
    final current = WeekCalculator.matrixMonthForDate(today);
    state = MatrixMonth(year: current.year, month: current.month);
  }

  void setMonth(int year, int month) {
    state = MatrixMonth(year: year, month: month);
  }
}

final selectedMatrixMonthProvider =
    NotifierProvider<SelectedMatrixMonthNotifier, MatrixMonth>(
      SelectedMatrixMonthNotifier.new,
    );

/// Controla los nodos colapsados en el árbol izquierdo de la matriz.
class CollapsedNodesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  void toggle(String nodeKey) {
    final next = Set<String>.from(state);
    if (!next.add(nodeKey)) {
      next.remove(nodeKey);
    }
    state = next;
  }

  bool isCollapsed(String nodeKey) => state.contains(nodeKey);

  /// Aplica una vista agrupada rápida por nivel jerárquico:
  /// - `1`: solo Macro-categorías visibles (colapsa todas las Macro-categorías)
  /// - `2`: hasta Categorías (expande Macros, colapsa Categorías)
  /// - `3`: hasta Subcategorías (expande Macros y Categorías, colapsa Subcategorías)
  /// - `4`: detalle completo hasta Conceptos (expande todo)
  void applyGroupingLevel(int maxLevel, MatrixViewModel viewModel) {
    final next = <String>{};
    final allMacros = <MacroCategoryGroup>[
      ...viewModel.incomeGroups,
      ...viewModel.expenseGroups,
    ];
    for (final macroGroup in allMacros) {
      if (maxLevel <= 1) {
        next.add('macro_${macroGroup.macroCategory.id}');
      }
      for (final catGroup in macroGroup.categories) {
        if (maxLevel <= 2) {
          next.add('cat_${catGroup.category.id}');
        }
        for (final subGroup in catGroup.subcategories) {
          if (maxLevel <= 3) {
            next.add('sub_${subGroup.subcategory.id}');
          }
        }
      }
    }
    state = next;
  }
}

final collapsedNodesProvider =
    NotifierProvider<CollapsedNodesNotifier, Set<String>>(
      CollapsedNodesNotifier.new,
    );

/// Estado asíncrono maestro que sincroniza con [CashFlowRepository].
class CashFlowDataNotifier extends AsyncNotifier<CashFlowSnapshot> {
  @override
  Future<CashFlowSnapshot> build() async {
    final repo = ref.watch(cashFlowRepositoryProvider);
    final snapshot = await repo.loadSnapshot();
    // La primera vez que se abre la app en un mes se fija su plan (foto de lo
    // proyectado) para poder comparar después plan contra real.
    final today = ref.read(todayProvider);
    if (!MonthPlanService.needsAutoCapture(snapshot, today)) return snapshot;
    final plan = MonthPlanService.capture(
      snapshot: snapshot,
      engine: ref.read(recurrenceEngineProvider),
      year: today.year,
      month: today.month,
      capturedOn: today,
    );
    await repo.saveMonthPlan(plan);
    return snapshot.copyWith(
      monthPlans: List<MonthPlanModel>.unmodifiable(<MonthPlanModel>[
        ...snapshot.monthPlans,
        plan,
      ]),
    );
  }

  // --- Plan mensual (plan vs real) ---

  /// Vuelve a fijar (o fija por primera vez) el plan del mes con los datos
  /// actuales, reemplazando la foto anterior de ese mes.
  Future<void> captureMonthPlan(int year, int month) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final current = state.valueOrNull ?? await repo.loadSnapshot();
    final plan = MonthPlanService.capture(
      snapshot: current,
      engine: ref.read(recurrenceEngineProvider),
      year: year,
      month: month,
      capturedOn: ref.read(todayProvider),
    );
    await repo.saveMonthPlan(plan);
    state = AsyncData(
      current.copyWith(
        monthPlans: _upsertById(current.monthPlans, plan, (p) => p.id),
      ),
    );
  }

  // --- Movimientos únicos ---

  Future<void> addTransaction(TransactionModel transaction) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveTransaction(transaction);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          transactions: _upsertById(
            current.transactions,
            transaction,
            (t) => t.id,
          ),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> updateTransaction(TransactionModel transaction) =>
      addTransaction(transaction);

  Future<void> deleteTransaction(String id) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.deleteTransaction(id);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          transactions: current.transactions.where((t) => t.id != id).toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  /// Convierte un movimiento único existente en una regla recurrente sin duplicarlo.
  Future<void> convertTransactionToRecurringRule({
    required String transactionId,
    required RecurringRuleModel rule,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    // Persistir primero la regla antes de eliminar la transacción original
    // para evitar pérdida de datos si falla la escritura.
    await repo.saveRecurringRule(rule);
    await repo.deleteTransaction(transactionId);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          transactions: current.transactions
              .where((t) => t.id != transactionId)
              .toList(),
          recurringRules: _upsertById(current.recurringRules, rule, (r) => r.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  /// Alterna entre `projected` y `actual` sin duplicar registros.
  /// - Movimiento único: actualiza el mismo registro.
  /// - Instancia recurrente: crea o actualiza la excepción `modified`.
  Future<void> toggleTransactionStatus(TransactionModel tx) async {
    final nextStatus = tx.isProjected
        ? TransactionStatus.actual
        : TransactionStatus.projected;

    if (!tx.isRecurringInstance) {
      await updateTransaction(tx.copyWith(status: nextStatus));
      return;
    }

    final ruleId = tx.recurringRuleId!;
    final originalDate = tx.originalOccurrenceDate ?? tx.date;
    final repo = ref.read(cashFlowRepositoryProvider);
    final allExceptions =
        state.valueOrNull?.recurrenceExceptions ??
        await repo.getRecurrenceExceptions();
    final existing = _findException(allExceptions, ruleId, originalDate);

    final updatedException = existing != null
        ? existing.copyWith(
            exceptionType: RecurrenceExceptionType.modified,
            overrideStatus: nextStatus,
          )
        : RecurrenceExceptionModel(
            id: _exceptionId(ruleId, originalDate),
            ruleId: ruleId,
            originalDate: originalDate,
            exceptionType: RecurrenceExceptionType.modified,
            overrideStatus: nextStatus,
          );

    await saveRecurrenceException(updatedException);
  }

  // --- Reglas recurrentes y excepciones ---

  Future<void> addRecurringRule(RecurringRuleModel rule) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveRecurringRule(rule);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          recurringRules: _upsertById(current.recurringRules, rule, (r) => r.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveRecurrenceException(
    RecurrenceExceptionModel exception,
  ) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final existingList =
        state.valueOrNull?.recurrenceExceptions ??
        await repo.getRecurrenceExceptions();

    // Eliminar también en persistencia cualquier duplicado lógico por (ruleId, originalDate)
    final duplicateIds = <String>{
      for (final e in existingList)
        if (e.id != exception.id &&
            e.ruleId == exception.ruleId &&
            WeekCalculator.isSameDay(e.originalDate, exception.originalDate))
          e.id,
    };

    await repo.saveRecurrenceException(exception);
    for (final dupId in duplicateIds) {
      await repo.deleteRecurrenceException(dupId);
    }

    final latest = state.valueOrNull;
    if (latest != null) {
      final filtered = latest.recurrenceExceptions
          .where(
            (e) =>
                e.id == exception.id ||
                (!duplicateIds.contains(e.id) &&
                    !(e.ruleId == exception.ruleId &&
                        WeekCalculator.isSameDay(
                          e.originalDate,
                          exception.originalDate,
                        ))),
          )
          .toList();
      state = AsyncData(
        latest.copyWith(
          recurrenceExceptions: _upsertById(filtered, exception, (e) => e.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  /// Edita únicamente una ocurrencia de una serie recurrente mediante excepción `modified`.
  Future<void> editSingleOccurrence({
    required TransactionModel originalInstance,
    required DateTime newDate,
    required int newAmountCents,
    required String newDescription,
    required TransactionStatus newStatus,
    required String newAccountId,
    String? newDestinationAccountId,
    String? newConceptId,
  }) async {
    final ruleId = originalInstance.recurringRuleId!;
    final originalDate =
        originalInstance.originalOccurrenceDate ?? originalInstance.date;
    final repo = ref.read(cashFlowRepositoryProvider);
    final allExceptions =
        state.valueOrNull?.recurrenceExceptions ??
        await repo.getRecurrenceExceptions();
    final existing = _findException(allExceptions, ruleId, originalDate);

    final exception = RecurrenceExceptionModel(
      id: existing?.id ?? _exceptionId(ruleId, originalDate),
      ruleId: ruleId,
      originalDate: originalDate,
      exceptionType: RecurrenceExceptionType.modified,
      overrideDate: newDate,
      overrideAmountCents: newAmountCents,
      overrideDescription: newDescription,
      overrideAccountId: newAccountId,
      overrideDestinationAccountId: newDestinationAccountId,
      overrideConceptId: newConceptId,
      overrideStatus: newStatus,
    );

    await saveRecurrenceException(exception);
  }

  /// Elimina únicamente una ocurrencia de una serie recurrente mediante excepción `deleted`.
  Future<void> deleteSingleOccurrence(TransactionModel instance) async {
    final ruleId = instance.recurringRuleId!;
    final originalDate = instance.originalOccurrenceDate ?? instance.date;
    final repo = ref.read(cashFlowRepositoryProvider);
    final allExceptions =
        state.valueOrNull?.recurrenceExceptions ??
        await repo.getRecurrenceExceptions();
    final existing = _findException(allExceptions, ruleId, originalDate);

    final exception = RecurrenceExceptionModel(
      id: existing?.id ?? _exceptionId(ruleId, originalDate),
      ruleId: ruleId,
      originalDate: originalDate,
      exceptionType: RecurrenceExceptionType.deleted,
    );

    await saveRecurrenceException(exception);
  }

  /// Edita una recurrencia desde [occurrenceOriginalDate] en adelante ("esta y las siguientes").
  ///
  /// - Si no existen ocurrencias previas válidas (o la nueva fecha inicia antes
  ///   de la regla original), actualiza la regla original directamente para evitar
  ///   reglas zombi o solapamientos.
  /// - Si existen ocurrencias previas, trunca la regla anterior al día previo
  ///   al mínimo entre [occurrenceOriginalDate] y [newRule.startDate] y guarda la nueva.
  Future<void> editRecurringThisAndFollowing({
    required RecurringRuleModel originalRule,
    required DateTime occurrenceOriginalDate,
    required RecurringRuleModel newRule,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final engine = ref.read(recurrenceEngineProvider);
    final snapshotBefore = state.valueOrNull ?? await repo.loadSnapshot();
    final normalizedOcc = WeekCalculator.dateOnly(occurrenceOriginalDate);

    // Corte seguro que evita solapamiento si newRule.startDate < normalizedOcc.
    final splitPoint =
        WeekCalculator.compareDates(newRule.startDate, normalizedOcc) < 0
        ? newRule.startDate
        : normalizedOcc;
    final previousEnd = WeekCalculator.addDays(splitPoint, -1);

    // Comprobar si la regla original tiene alguna ocurrencia real antes del corte
    // (evita crear reglas "zombi" en monthly/semiMonthly).
    final hasPriorOccurrences =
        WeekCalculator.compareDates(previousEnd, originalRule.startDate) >= 0 &&
        engine
            .generateInstances(
              rules: <RecurringRuleModel>[originalRule],
              exceptions: const <RecurrenceExceptionModel>[],
              rangeStart: originalRule.startDate,
              rangeEnd: previousEnd,
            )
            .isNotEmpty;

    // Estado propio de la ocurrencia editada (p. ej. ya marcada Realizada),
    // que se conserva en la primera ocurrencia de la serie resultante.
    final actedStatus = _findException(
      snapshotBefore.recurrenceExceptions,
      originalRule.id,
      normalizedOcc,
    )?.overrideStatus;

    // Las ocurrencias desde el corte que ya fueron adelantadas antes del corte
    // se conservan como movimientos únicos; el resto de excepciones se elimina.
    final detachResult = await _detachOccurrencesFromSplit(
      rule: originalRule,
      splitPoint: splitPoint,
      actedOccurrenceDate: normalizedOcc,
      exceptions: snapshotBefore.recurrenceExceptions,
    );
    final removeIds = detachResult.removedIds;

    if (!hasPriorOccurrences) {
      final updated = newRule.copyWith(id: originalRule.id);
      await repo.saveRecurringRule(updated);
      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(
          latest.copyWith(
            recurringRules: _upsertById(
              latest.recurringRules,
              updated,
              (r) => r.id,
            ),
            recurrenceExceptions: latest.recurrenceExceptions
                .where((e) => !removeIds.contains(e.id))
                .toList(),
          ),
        );
      } else {
        ref.invalidateSelf();
      }
      await _suppressDetachedDuplicates(
        updated,
        detachResult.detachedOriginalDates,
      );
      await _carryOverFirstOccurrenceStatus(updated, actedStatus);
      return;
    }

    // Dividir la serie: acortar la regla original al día anterior y guardar la nueva.
    final truncatedPrevious = originalRule.copyWith(
      endDate: previousEnd,
      clearMaxOccurrences: true,
    );
    await repo.saveRecurringRule(truncatedPrevious);
    await repo.saveRecurringRule(newRule);

    final latest = state.valueOrNull;
    if (latest != null) {
      var rules = _upsertById(
        latest.recurringRules,
        truncatedPrevious,
        (r) => r.id,
      );
      rules = _upsertById(rules, newRule, (r) => r.id);
      state = AsyncData(
        latest.copyWith(
          recurringRules: rules,
          recurrenceExceptions: latest.recurrenceExceptions
              .where((e) => !removeIds.contains(e.id))
              .toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }

    await _suppressDetachedDuplicates(
      newRule,
      detachResult.detachedOriginalDates,
    );
    await _carryOverFirstOccurrenceStatus(newRule, actedStatus);
  }

  /// Elimina una recurrencia desde [occurrenceOriginalDate] en adelante ("esta y las siguientes").
  Future<void> deleteRecurringThisAndFollowing({
    required RecurringRuleModel originalRule,
    required DateTime occurrenceOriginalDate,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final engine = ref.read(recurrenceEngineProvider);
    final normalizedOcc = WeekCalculator.dateOnly(occurrenceOriginalDate);
    final previousEnd = WeekCalculator.addDays(normalizedOcc, -1);

    final hasPriorOccurrences =
        WeekCalculator.compareDates(previousEnd, originalRule.startDate) >= 0 &&
        engine
            .generateInstances(
              rules: <RecurringRuleModel>[originalRule],
              exceptions: const <RecurrenceExceptionModel>[],
              rangeStart: originalRule.startDate,
              rangeEnd: previousEnd,
            )
            .isNotEmpty;

    // Antes de truncar o eliminar la regla, conservar como movimientos únicos
    // las ocurrencias desde el corte que fueron adelantadas antes del corte.
    final snapshotBefore = state.valueOrNull ?? await repo.loadSnapshot();
    final detachResult = await _detachOccurrencesFromSplit(
      rule: originalRule,
      splitPoint: normalizedOcc,
      actedOccurrenceDate: normalizedOcc,
      exceptions: snapshotBefore.recurrenceExceptions,
    );
    final removeIds = detachResult.removedIds;

    if (!hasPriorOccurrences) {
      await deleteEntireRecurringRule(originalRule.id);
      return;
    }

    final truncated = originalRule.copyWith(
      endDate: previousEnd,
      clearMaxOccurrences: true,
    );
    await repo.saveRecurringRule(truncated);

    final latest = state.valueOrNull;
    if (latest != null) {
      state = AsyncData(
        latest.copyWith(
          recurringRules: _upsertById(
            latest.recurringRules,
            truncated,
            (r) => r.id,
          ),
          recurrenceExceptions: latest.recurrenceExceptions
              .where((e) => !removeIds.contains(e.id))
              .toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  /// Elimina completamente una regla recurrente y todas sus excepciones.
  Future<void> deleteEntireRecurringRule(String ruleId) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final snapshotBefore = state.valueOrNull ?? await repo.loadSnapshot();

    await repo.deleteRecurringRule(ruleId);
    final relatedExceptions = snapshotBefore.recurrenceExceptions
        .where((e) => e.ruleId == ruleId)
        .toList();
    for (final ex in relatedExceptions) {
      await repo.deleteRecurrenceException(ex.id);
    }

    final latest = state.valueOrNull;
    if (latest != null) {
      state = AsyncData(
        latest.copyWith(
          recurringRules: latest.recurringRules
              .where((r) => r.id != ruleId)
              .toList(),
          recurrenceExceptions: latest.recurrenceExceptions
              .where((e) => e.ruleId != ruleId)
              .toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  // --- CRUD de Macro-categorías, Subcategorías y Conceptos ---

  Future<void> saveMacroCategory(MacroCategoryModel macroCategory) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveMacroCategory(macroCategory);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          macroCategories: _upsertById(
            current.macroCategories,
            macroCategory,
            (m) => m.id,
          ),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> deleteMacroCategory(String id) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.deleteMacroCategory(id);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          macroCategories: current.macroCategories
              .where((m) => m.id != id)
              .toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveCategory(CategoryModel category) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveCategory(category);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          categories: _upsertById(current.categories, category, (c) => c.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> deleteCategory(String id) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.deleteCategory(id);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          categories: current.categories.where((c) => c.id != id).toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveSubcategory(SubcategoryModel subcategory) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveSubcategory(subcategory);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          subcategories: _upsertById(
            current.subcategories,
            subcategory,
            (s) => s.id,
          ),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> deleteSubcategory(String id) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.deleteSubcategory(id);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          subcategories: current.subcategories
              .where((s) => s.id != id)
              .toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveConcept(ConceptModel concept) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveConcept(concept);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          concepts: _upsertById(current.concepts, concept, (c) => c.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> deleteConcept(String id) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.deleteConcept(id);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          concepts: current.concepts.where((c) => c.id != id).toList(),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  // --- Configuración y Cuentas ---

  Future<void> updateSettings(AppSettingsModel settings) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveSettings(settings);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(settings: settings));
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveAccount(AccountModel account) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveAccount(account);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          accounts: _upsertById(current.accounts, account, (a) => a.id),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> saveSettingsAndAccounts({
    required AppSettingsModel settings,
    required List<AccountModel> updatedAccounts,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.saveSettings(settings);
    for (final account in updatedAccounts) {
      await repo.saveAccount(account);
    }

    final current = state.valueOrNull;
    if (current != null) {
      final byId = <String, AccountModel>{
        for (final account in updatedAccounts) account.id: account,
      };
      final merged = <AccountModel>[];
      final seen = <String>{};
      for (final existing in current.accounts) {
        final replacement = byId[existing.id];
        if (replacement != null) {
          merged.add(replacement);
          seen.add(existing.id);
        } else {
          merged.add(existing);
        }
      }
      for (final account in updatedAccounts) {
        if (seen.add(account.id)) {
          merged.add(account);
        }
      }

      state = AsyncData(
        current.copyWith(
          settings: settings,
          accounts: List<AccountModel>.unmodifiable(merged),
        ),
      );
    } else {
      ref.invalidateSelf();
    }
  }

  Future<void> resetToDemoData({DateTime? referenceToday}) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final today = referenceToday ?? ref.read(todayProvider);
    final seed = MockSeedService.createSeedData(referenceToday: today);
    await repo.replaceAll(seed);
    state = AsyncData(seed);
  }

  /// Elimina todos los movimientos manuales, reglas recurrentes y excepciones
  /// conservando la estructura jerárquica y las cuentas.
  Future<void> clearAllMovements({
    bool resetAccountBalancesToZero = false,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final current = state.valueOrNull ?? await repo.loadSnapshot();
    final updatedAccounts = resetAccountBalancesToZero
        ? current.accounts
              .map((a) => a.copyWith(initialBalanceCents: 0))
              .toList()
        : current.accounts;
    final cleared = current.copyWith(
      accounts: List<AccountModel>.unmodifiable(updatedAccounts),
      transactions: const <TransactionModel>[],
      recurringRules: const <RecurringRuleModel>[],
      recurrenceExceptions: const <RecurrenceExceptionModel>[],
      // Los planes guardados describen movimientos que ya no existen.
      monthPlans: const <MonthPlanModel>[],
    );
    await repo.replaceAll(cleared);
    state = AsyncData(cleared);
  }

  /// Reemplaza todo el estado persistido por un respaldo validado (Fase 5).
  Future<void> importSnapshot(CashFlowSnapshot snapshot) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    await repo.replaceAll(snapshot);
    state = AsyncData(snapshot);
  }

  // --- Helpers internos ---

  /// Prepara el corte de una serie en [splitPoint] ("esta y las siguientes"):
  ///
  /// - Las ocurrencias con fecha original `>= splitPoint` que una excepción
  ///   `modified` adelantó a una fecha `< splitPoint` se convierten en
  ///   movimientos únicos, con los mismos valores que muestran hoy. Si no, se
  ///   perderían al truncar la regla, porque el motor deja de recorrer la serie
  ///   en su `endDate`.
  /// - Todas las excepciones de la regla con fecha original `>= splitPoint` se
  ///   eliminan.
  ///
  /// La ocurrencia sobre la que actúa el usuario ([actedOccurrenceDate], por
  /// fecha original) nunca se conserva: se elimina o la reemplaza la regla nueva.
  ///
  /// Devuelve los IDs de las excepciones eliminadas y las fechas originales de
  /// las ocurrencias convertidas en movimientos únicos.
  Future<({Set<String> removedIds, List<DateTime> detachedOriginalDates})>
  _detachOccurrencesFromSplit({
    required RecurringRuleModel rule,
    required DateTime splitPoint,
    required DateTime actedOccurrenceDate,
    required List<RecurrenceExceptionModel> exceptions,
  }) async {
    final repo = ref.read(cashFlowRepositoryProvider);
    final engine = ref.read(recurrenceEngineProvider);

    final ruleExceptions = exceptions
        .where((e) => e.ruleId == rule.id)
        .toList();
    final fromSplit = ruleExceptions
        .where(
          (e) => WeekCalculator.compareDates(e.originalDate, splitPoint) >= 0,
        )
        .toList();

    final detached = <TransactionModel>[];
    for (final ex in fromSplit) {
      final moved = ex.overrideDate;
      if (ex.exceptionType != RecurrenceExceptionType.modified ||
          moved == null ||
          WeekCalculator.isSameDay(ex.originalDate, actedOccurrenceDate) ||
          WeekCalculator.compareDates(moved, splitPoint) >= 0) {
        continue;
      }
      final instances = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: ruleExceptions,
        rangeStart: moved,
        rangeEnd: moved,
      );
      for (final instance in instances) {
        final original = instance.originalOccurrenceDate;
        if (original != null &&
            WeekCalculator.isSameDay(original, ex.originalDate)) {
          detached.add(
            instance.copyWith(
              id: 'tx_${ex.id}',
              clearRecurringRuleId: true,
              clearOriginalOccurrenceDate: true,
            ),
          );
        }
      }
    }

    // Persistir primero los movimientos únicos y luego borrar las excepciones,
    // para no perder datos si falla una escritura.
    for (final tx in detached) {
      await repo.saveTransaction(tx);
    }
    final removeIds = <String>{for (final e in fromSplit) e.id};
    for (final id in removeIds) {
      await repo.deleteRecurrenceException(id);
    }

    final latest = state.valueOrNull;
    if (latest != null) {
      var transactions = latest.transactions;
      for (final tx in detached) {
        transactions = _upsertById(transactions, tx, (t) => t.id);
      }
      state = AsyncData(
        latest.copyWith(
          transactions: transactions,
          recurrenceExceptions: latest.recurrenceExceptions
              .where((e) => !removeIds.contains(e.id))
              .toList(),
        ),
      );
    }
    return (
      removedIds: removeIds,
      detachedOriginalDates: <DateTime>[
        for (final ex in fromSplit)
          if (detached.any((t) => t.id == 'tx_${ex.id}')) ex.originalDate,
      ],
    );
  }

  /// Si [rule] vuelve a generar una ocurrencia en alguna de las
  /// [originalDates] ya convertidas en movimientos únicos, la marca como
  /// eliminada para no duplicar ese movimiento.
  Future<void> _suppressDetachedDuplicates(
    RecurringRuleModel rule,
    List<DateTime> originalDates,
  ) async {
    final engine = ref.read(recurrenceEngineProvider);
    for (final date in originalDates) {
      final generatesDate = engine
          .generateInstances(
            rules: <RecurringRuleModel>[rule],
            exceptions: const <RecurrenceExceptionModel>[],
            rangeStart: date,
            rangeEnd: date,
          )
          .any((t) => WeekCalculator.isSameDay(t.date, date));
      if (!generatesDate) continue;
      await saveRecurrenceException(
        RecurrenceExceptionModel(
          id: _exceptionId(rule.id, date),
          ruleId: rule.id,
          originalDate: date,
          exceptionType: RecurrenceExceptionType.deleted,
        ),
      );
    }
  }

  /// Conserva en la primera ocurrencia de [rule] el estado propio [status] de
  /// la ocurrencia editada, si difiere del estado por defecto de la serie.
  Future<void> _carryOverFirstOccurrenceStatus(
    RecurringRuleModel rule,
    TransactionStatus? status,
  ) async {
    if (status == null || status == rule.defaultStatus) return;
    final first = rule.startDate;
    final generatesFirst = ref
        .read(recurrenceEngineProvider)
        .generateInstances(
          rules: <RecurringRuleModel>[rule],
          exceptions: const <RecurrenceExceptionModel>[],
          rangeStart: first,
          rangeEnd: first,
        )
        .isNotEmpty;
    if (!generatesFirst) return;
    await saveRecurrenceException(
      RecurrenceExceptionModel(
        id: _exceptionId(rule.id, first),
        ruleId: rule.id,
        originalDate: first,
        exceptionType: RecurrenceExceptionType.modified,
        overrideStatus: status,
      ),
    );
  }

  static String _exceptionId(String ruleId, DateTime originalDate) =>
      'exc_${ruleId}_${WeekCalculator.toIsoDate(originalDate)}';

  static RecurrenceExceptionModel? _findException(
    List<RecurrenceExceptionModel> exceptions,
    String ruleId,
    DateTime originalDate,
  ) {
    for (final ex in exceptions) {
      if (ex.ruleId == ruleId &&
          WeekCalculator.isSameDay(ex.originalDate, originalDate)) {
        return ex;
      }
    }
    return null;
  }

  static List<T> _upsertById<T>(
    List<T> items,
    T item,
    String Function(T) idOf,
  ) {
    final targetId = idOf(item);
    final updated = <T>[];
    var replaced = false;
    for (final existing in items) {
      if (idOf(existing) == targetId) {
        updated.add(item);
        replaced = true;
      } else {
        updated.add(existing);
      }
    }
    if (!replaced) {
      updated.add(item);
    }
    return List<T>.unmodifiable(updated);
  }
}

final cashFlowDataProvider =
    AsyncNotifierProvider<CashFlowDataNotifier, CashFlowSnapshot>(
      CashFlowDataNotifier.new,
    );

/// Qué valores muestran las filas de Ingresos y Gastos de la matriz.
enum MatrixValueMode {
  /// Proyección vigente: todos los movimientos (proyectados y realizados).
  projected,

  /// Plan fijado del mes ([MonthPlanModel]).
  plan,

  /// Solo los movimientos marcados como Realizados.
  actual,

  /// Real − Plan, solo en los tramos que ya empezaron.
  difference;

  String get label => switch (this) {
    MatrixValueMode.projected => 'Proyectado',
    MatrixValueMode.plan => 'Plan',
    MatrixValueMode.actual => 'Real',
    MatrixValueMode.difference => 'Diferencia',
  };
}

class MatrixValueModeNotifier extends Notifier<MatrixValueMode> {
  @override
  MatrixValueMode build() => MatrixValueMode.projected;

  void select(MatrixValueMode mode) => state = mode;
}

final matrixValueModeProvider =
    NotifierProvider<MatrixValueModeNotifier, MatrixValueMode>(
      MatrixValueModeNotifier.new,
    );

/// Montos de las filas de Ingresos y Gastos de la matriz para un
/// [MatrixValueMode], agregados en los 4 niveles y por sección.
///
/// Un tramo fuera de [includedWeekKeys] no tiene valor (en Diferencia, los
/// tramos que todavía no empiezan) y no suma en los totales del mes.
class MatrixModeValues {
  const MatrixModeValues({
    required this.includedWeekKeys,
    required this.conceptWeek,
    required this.subcategoryWeek,
    required this.categoryWeek,
    required this.macroCategoryWeek,
    required this.conceptMonth,
    required this.subcategoryMonth,
    required this.categoryMonth,
    required this.macroCategoryMonth,
    required this.incomeWeek,
    required this.expenseWeek,
    required this.incomeMonth,
    required this.expenseMonth,
  });

  final Set<String> includedWeekKeys;
  final Map<String, Map<String, int>> conceptWeek;
  final Map<String, Map<String, int>> subcategoryWeek;
  final Map<String, Map<String, int>> categoryWeek;
  final Map<String, Map<String, int>> macroCategoryWeek;
  final Map<String, int> conceptMonth;
  final Map<String, int> subcategoryMonth;
  final Map<String, int> categoryMonth;
  final Map<String, int> macroCategoryMonth;
  final Map<String, int> incomeWeek;
  final Map<String, int> expenseWeek;
  final int incomeMonth;
  final int expenseMonth;

  bool includesWeek(String weekKey) => includedWeekKeys.contains(weekKey);

  /// Agrega [valueOf] (por Concepto y tramo) siguiendo el árbol visible.
  static MatrixModeValues aggregate({
    required List<MacroCategoryGroup> incomeGroups,
    required List<MacroCategoryGroup> expenseGroups,
    required List<WeekRange> weeks,
    required Set<String> includedWeekKeys,
    required int Function(String conceptId, String weekKey) valueOf,
  }) {
    final conceptWeek = <String, Map<String, int>>{};
    final subcategoryWeek = <String, Map<String, int>>{};
    final categoryWeek = <String, Map<String, int>>{};
    final macroCategoryWeek = <String, Map<String, int>>{};
    final conceptMonth = <String, int>{};
    final subcategoryMonth = <String, int>{};
    final categoryMonth = <String, int>{};
    final macroCategoryMonth = <String, int>{};
    final sectionWeek = <bool, Map<String, int>>{
      true: <String, int>{},
      false: <String, int>{},
    };
    final sectionMonth = <bool, int>{true: 0, false: 0};

    void add(Map<String, int> map, String key, int value) {
      map[key] = (map[key] ?? 0) + value;
    }

    for (final (groups, isIncome) in <(List<MacroCategoryGroup>, bool)>[
      (incomeGroups, true),
      (expenseGroups, false),
    ]) {
      for (final macroGroup in groups) {
        final macroId = macroGroup.macroCategory.id;
        final macroWeek = macroCategoryWeek.putIfAbsent(
          macroId,
          () => <String, int>{},
        );
        macroCategoryMonth[macroId] = 0;
        for (final catGroup in macroGroup.categories) {
          final catId = catGroup.category.id;
          final catWeek = categoryWeek.putIfAbsent(
            catId,
            () => <String, int>{},
          );
          categoryMonth[catId] = 0;
          for (final subGroup in catGroup.subcategories) {
            final subId = subGroup.subcategory.id;
            final subWeek = subcategoryWeek.putIfAbsent(
              subId,
              () => <String, int>{},
            );
            subcategoryMonth[subId] = 0;
            for (final concept in subGroup.concepts) {
              final cWeek = conceptWeek.putIfAbsent(
                concept.id,
                () => <String, int>{},
              );
              conceptMonth[concept.id] = 0;
              for (final week in weeks) {
                if (!includedWeekKeys.contains(week.key)) continue;
                final value = valueOf(concept.id, week.key);
                add(cWeek, week.key, value);
                add(subWeek, week.key, value);
                add(catWeek, week.key, value);
                add(macroWeek, week.key, value);
                add(sectionWeek[isIncome]!, week.key, value);
                add(conceptMonth, concept.id, value);
                add(subcategoryMonth, subId, value);
                add(categoryMonth, catId, value);
                add(macroCategoryMonth, macroId, value);
                sectionMonth[isIncome] = sectionMonth[isIncome]! + value;
              }
            }
          }
        }
      }
    }

    return MatrixModeValues(
      includedWeekKeys: includedWeekKeys,
      conceptWeek: conceptWeek,
      subcategoryWeek: subcategoryWeek,
      categoryWeek: categoryWeek,
      macroCategoryWeek: macroCategoryWeek,
      conceptMonth: conceptMonth,
      subcategoryMonth: subcategoryMonth,
      categoryMonth: categoryMonth,
      macroCategoryMonth: macroCategoryMonth,
      incomeWeek: sectionWeek[true]!,
      expenseWeek: sectionWeek[false]!,
      incomeMonth: sectionMonth[true]!,
      expenseMonth: sectionMonth[false]!,
    );
  }
}

/// Datos calculados para una celda (Concepto + Semana o Transferencias + Semana).
class MatrixCellData {
  const MatrixCellData({
    required this.transactions,
    required this.totalCents,
    required this.hasProjected,
    required this.hasOverdueProjected,
  });

  static const MatrixCellData empty = MatrixCellData(
    transactions: <TransactionModel>[],
    totalCents: 0,
    hasProjected: false,
    hasOverdueProjected: false,
  );

  final List<TransactionModel> transactions;
  final int totalCents;
  final bool hasProjected;
  final bool hasOverdueProjected;
}

/// Subcategoría (nivel 3) agrupada con sus conceptos activos (nivel 4).
class SubcategoryGroup {
  const SubcategoryGroup({required this.subcategory, required this.concepts});

  final SubcategoryModel subcategory;
  final List<ConceptModel> concepts;
}

/// Categoría (nivel 2) agrupada con sus subcategorías activas (nivel 3).
class CategoryGroup {
  const CategoryGroup({required this.category, required this.subcategories});

  final CategoryModel category;
  final List<SubcategoryGroup> subcategories;
}

/// Macro-categoría (nivel 1) agrupada con sus categorías activas (nivel 2).
class MacroCategoryGroup {
  const MacroCategoryGroup({
    required this.macroCategory,
    required this.categories,
  });

  final MacroCategoryModel macroCategory;
  final List<CategoryGroup> categories;
}

/// Modelo de vista completo para renderizar la matriz de un mes seleccionado.
class MatrixViewModel {
  const MatrixViewModel({
    required this.month,
    required this.weeks,
    required this.settings,
    required this.accounts,
    required this.accountsById,
    required this.recurringRulesById,
    required this.incomeGroups,
    required this.expenseGroups,
    required this.weeklySummaries,
    required this.conceptCells,
    required this.transferCells,
    required this.subcategoryWeekTotals,
    required this.categoryWeekTotals,
    required this.macroCategoryWeekTotals,
    required this.conceptMonthTotals,
    required this.subcategoryMonthTotals,
    required this.categoryMonthTotals,
    required this.macroCategoryMonthTotals,
    required this.monthOpeningBalanceCents,
    required this.monthTotalIncomeCents,
    required this.monthTotalExpenseCents,
    required this.monthTotalTransferCents,
    required this.monthClosingBalanceCents,
    required this.hasValidWeeksInMonth,
    required this.realBalanceTodayCents,
    required this.projectedEndOfMonthCents,
    required this.today,
    required this.monthPlan,
    required this.planValues,
    required this.actualValues,
    required this.differenceValues,
  });

  final MatrixMonth month;
  final List<WeekRange> weeks;
  final AppSettingsModel settings;
  final List<AccountModel> accounts;
  final Map<String, AccountModel> accountsById;
  final Map<String, RecurringRuleModel> recurringRulesById;
  final List<MacroCategoryGroup> incomeGroups;
  final List<MacroCategoryGroup> expenseGroups;

  /// Clave = `week.key` (inicio de tramo `YYYY-MM-DD`). Null si la semana es anterior a `startDate`.
  final Map<String, WeeklyBalanceSummary> weeklySummaries;

  /// `[conceptId][weekKey]` -> [MatrixCellData]
  final Map<String, Map<String, MatrixCellData>> conceptCells;

  /// `[weekKey]` -> [MatrixCellData] de transferencias
  final Map<String, MatrixCellData> transferCells;

  /// `[subcategoryId][weekKey]` -> suma en centavos
  final Map<String, Map<String, int>> subcategoryWeekTotals;

  /// `[categoryId][weekKey]` -> suma en centavos
  final Map<String, Map<String, int>> categoryWeekTotals;

  /// `[macroCategoryId][weekKey]` -> suma en centavos
  final Map<String, Map<String, int>> macroCategoryWeekTotals;

  /// `[conceptId]` -> suma en las semanas del mes de la matriz
  final Map<String, int> conceptMonthTotals;

  /// `[subcategoryId]` -> suma en las semanas del mes de la matriz
  final Map<String, int> subcategoryMonthTotals;

  /// `[categoryId]` -> suma en las semanas del mes de la matriz
  final Map<String, int> categoryMonthTotals;

  /// `[macroCategoryId]` -> suma en las semanas del mes de la matriz
  final Map<String, int> macroCategoryMonthTotals;

  final int monthOpeningBalanceCents;
  final int monthTotalIncomeCents;
  final int monthTotalExpenseCents;
  final int monthTotalTransferCents;
  final int monthClosingBalanceCents;
  final bool hasValidWeeksInMonth;

  final int realBalanceTodayCents;
  final int projectedEndOfMonthCents;
  final DateTime today;

  /// Plan fijado del mes de la matriz (null si nunca se fijó).
  final MonthPlanModel? monthPlan;

  /// Plan fijado (todo el mes; ceros si no hay plan).
  final MatrixModeValues planValues;

  /// Solo movimientos Realizados (todo el mes).
  final MatrixModeValues actualValues;

  /// Real − Plan en los tramos que ya empezaron (`inicio <= hoy`).
  final MatrixModeValues differenceValues;

  /// Valores para [mode]; null en [MatrixValueMode.projected], que usa los
  /// totales de siempre (con resaltado de presupuestos y proyectados).
  MatrixModeValues? valuesFor(MatrixValueMode mode) => switch (mode) {
    MatrixValueMode.projected => null,
    MatrixValueMode.plan => planValues,
    MatrixValueMode.actual => actualValues,
    MatrixValueMode.difference => differenceValues,
  };

  int get monthNetFlowCents => monthTotalIncomeCents - monthTotalExpenseCents;

  MatrixCellData cellForConcept(String conceptId, String weekKey) {
    return conceptCells[conceptId]?[weekKey] ?? MatrixCellData.empty;
  }

  MatrixCellData cellForTransfers(String weekKey) {
    return transferCells[weekKey] ?? MatrixCellData.empty;
  }

  int totalForSubcategoryWeek(String subcategoryId, String weekKey) {
    return subcategoryWeekTotals[subcategoryId]?[weekKey] ?? 0;
  }

  int totalForCategoryWeek(String categoryId, String weekKey) {
    return categoryWeekTotals[categoryId]?[weekKey] ?? 0;
  }

  int totalForMacroCategoryWeek(String macroCategoryId, String weekKey) {
    return macroCategoryWeekTotals[macroCategoryId]?[weekKey] ?? 0;
  }

  bool isWeekBeforeStart(WeekRange week) {
    return WeekCalculator.compareDates(week.start, settings.startDate) < 0;
  }

  /// Compara con el presupuesto semanal proporcional a los días del tramo
  /// (ver [ConceptModel.weeklyBudgetCentsFor]).
  bool isConceptOverWeeklyBudget(ConceptModel concept, String weekKey) {
    WeekRange? week;
    for (final w in weeks) {
      if (w.key == weekKey) {
        week = w;
        break;
      }
    }
    final budget = week == null ? null : concept.weeklyBudgetCentsFor(week);
    if (budget == null) return false;
    return cellForConcept(concept.id, weekKey).totalCents > budget;
  }

  bool isConceptOverMonthlyBudget(ConceptModel concept) {
    if (concept.budgetCents == null ||
        concept.budgetPeriod != BudgetPeriod.monthly) {
      return false;
    }
    return (conceptMonthTotals[concept.id] ?? 0) > concept.budgetCents!;
  }
}

/// Proveedor derivado que combina repositorio, recurrencias y cálculo de saldos.
final matrixViewModelProvider = Provider<AsyncValue<MatrixViewModel>>((ref) {
  final snapshotAsync = ref.watch(cashFlowDataProvider);
  final selectedMonth = ref.watch(selectedMatrixMonthProvider);
  final engine = ref.watch(recurrenceEngineProvider);
  final today = ref.watch(todayProvider);

  return snapshotAsync.whenData((snapshot) {
    final weeks = WeekCalculator.weeksForMatrixMonth(
      selectedMonth.year,
      selectedMonth.month,
    );
    final monthEndDate = weeks.last.end;
    final startDate = snapshot.settings.startDate;

    final calcThroughDate =
        WeekCalculator.compareDates(monthEndDate, today) >= 0
        ? monthEndDate
        : today;

    final recurringInstances =
        WeekCalculator.compareDates(calcThroughDate, startDate) >= 0
        ? engine.generateInstances(
            rules: snapshot.recurringRules,
            exceptions: snapshot.recurrenceExceptions,
            rangeStart: startDate,
            rangeEnd: calcThroughDate,
          )
        : const <TransactionModel>[];

    final allTransactions = <TransactionModel>[
      ...snapshot.transactions,
      ...recurringInstances,
    ];

    final weeklySummaries = BalanceCalculator.calculateWeeklyBalances(
      accounts: snapshot.accounts,
      startDate: startDate,
      throughDate: calcThroughDate,
      transactions: allTransactions,
    );

    final visibleWeekKeys = <String>{for (final w in weeks) w.key};

    // Indexar transacciones visibles en las semanas del mes de la matriz.
    final txByConceptWeek = <String, Map<String, List<TransactionModel>>>{};
    final transfersByWeek = <String, List<TransactionModel>>{};

    for (final tx in allTransactions) {
      if (WeekCalculator.compareDates(tx.date, startDate) < 0) continue;
      final weekKey = WeekCalculator.periodKeyForDate(tx.date);
      if (!visibleWeekKeys.contains(weekKey)) continue;

      if (tx.type == TransactionType.transfer) {
        transfersByWeek
            .putIfAbsent(weekKey, () => <TransactionModel>[])
            .add(tx);
      } else if (tx.conceptId != null) {
        txByConceptWeek
            .putIfAbsent(tx.conceptId!, () => <String, List<TransactionModel>>{})
            .putIfAbsent(weekKey, () => <TransactionModel>[])
            .add(tx);
      }
    }

    MatrixCellData buildCellData(List<TransactionModel> list) {
      if (list.isEmpty) return MatrixCellData.empty;
      final sorted = List<TransactionModel>.from(list)
        ..sort((a, b) => WeekCalculator.compareDates(a.date, b.date));
      var total = 0;
      var hasProjected = false;
      var hasOverdueProjected = false;
      for (final tx in sorted) {
        total += tx.amountCents;
        if (tx.isProjected) {
          hasProjected = true;
          if (WeekCalculator.compareDates(tx.date, today) < 0) {
            hasOverdueProjected = true;
          }
        }
      }
      return MatrixCellData(
        transactions: List<TransactionModel>.unmodifiable(sorted),
        totalCents: total,
        hasProjected: hasProjected,
        hasOverdueProjected: hasOverdueProjected,
      );
    }

    final conceptCells = <String, Map<String, MatrixCellData>>{};
    for (final entry in txByConceptWeek.entries) {
      conceptCells[entry.key] = <String, MatrixCellData>{
        for (final weekEntry in entry.value.entries)
          weekEntry.key: buildCellData(weekEntry.value),
      };
    }

    final transferCells = <String, MatrixCellData>{
      for (final weekEntry in transfersByWeek.entries)
        weekEntry.key: buildCellData(weekEntry.value),
    };

    // Ordenar árbol de 4 niveles: Macro-categoría -> Categoría -> Subcategoría -> Concepto.
    // Un nodo (o descendiente de un ancestro archivado) solo se muestra si está
    // activamente vigente o si tiene movimientos visibles en el mes, para que
    // archivar un padre oculte su subárbol sin dejar montos "fantasma".
    final monthPlan = MonthPlanService.planFor(
      snapshot.monthPlans,
      selectedMonth.year,
      selectedMonth.month,
    );
    // Un concepto planeado (aunque luego se archive o se borren sus
    // movimientos) sigue visible para que su desviación no desaparezca.
    final conceptIdsWithVisibleTx = <String>{
      ...txByConceptWeek.keys,
      ...?monthPlan?.conceptWeekCents.keys,
    };
    final macroById = <String, MacroCategoryModel>{
      for (final m in snapshot.macroCategories) m.id: m,
    };
    final catById = <String, CategoryModel>{
      for (final c in snapshot.categories) c.id: c,
    };
    final subById = <String, SubcategoryModel>{
      for (final s in snapshot.subcategories) s.id: s,
    };

    bool isCatArchivedOrAncestor(CategoryModel cat) =>
        cat.isArchived || (macroById[cat.macroCategoryId]?.isArchived ?? false);

    bool isSubArchivedOrAncestor(SubcategoryModel sub) {
      final cat = catById[sub.categoryId];
      return sub.isArchived || (cat != null && isCatArchivedOrAncestor(cat));
    }

    bool isConceptArchivedOrAncestor(ConceptModel concept) {
      final sub = subById[concept.subcategoryId];
      return concept.isArchived ||
          (sub != null && isSubArchivedOrAncestor(sub));
    }

    final visibleConcepts =
        snapshot.concepts
            .where(
              (c) =>
                  !isConceptArchivedOrAncestor(c) ||
                  conceptIdsWithVisibleTx.contains(c.id),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final conceptsBySub = <String, List<ConceptModel>>{};
    for (final concept in visibleConcepts) {
      conceptsBySub
          .putIfAbsent(concept.subcategoryId, () => <ConceptModel>[])
          .add(concept);
    }

    final visibleSubs =
        snapshot.subcategories
            .where(
              (s) =>
                  !isSubArchivedOrAncestor(s) ||
                  (conceptsBySub[s.id]?.isNotEmpty ?? false),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final subGroupsByCat = <String, List<SubcategoryGroup>>{};
    for (final sub in visibleSubs) {
      subGroupsByCat
          .putIfAbsent(sub.categoryId, () => <SubcategoryGroup>[])
          .add(
            SubcategoryGroup(
              subcategory: sub,
              concepts: List<ConceptModel>.unmodifiable(
                conceptsBySub[sub.id] ?? const <ConceptModel>[],
              ),
            ),
          );
    }

    final visibleCats =
        snapshot.categories
            .where(
              (c) =>
                  !isCatArchivedOrAncestor(c) ||
                  (subGroupsByCat[c.id]?.isNotEmpty ?? false),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final catGroupsByMacro = <String, List<CategoryGroup>>{};
    for (final cat in visibleCats) {
      catGroupsByMacro
          .putIfAbsent(cat.macroCategoryId, () => <CategoryGroup>[])
          .add(
            CategoryGroup(
              category: cat,
              subcategories: List<SubcategoryGroup>.unmodifiable(
                subGroupsByCat[cat.id] ?? const <SubcategoryGroup>[],
              ),
            ),
          );
    }

    final visibleMacros =
        snapshot.macroCategories
            .where(
              (m) =>
                  !m.isArchived ||
                  (catGroupsByMacro[m.id]?.isNotEmpty ?? false),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final incomeGroups = <MacroCategoryGroup>[];
    final expenseGroups = <MacroCategoryGroup>[];

    for (final macro in visibleMacros) {
      final group = MacroCategoryGroup(
        macroCategory: macro,
        categories: List<CategoryGroup>.unmodifiable(
          catGroupsByMacro[macro.id] ?? const <CategoryGroup>[],
        ),
      );
      if (macro.type == MacroCategoryType.income) {
        incomeGroups.add(group);
      } else {
        expenseGroups.add(group);
      }
    }

    // Calcular totales en los 4 niveles (semanal y mensual).
    final subcategoryWeekTotals = <String, Map<String, int>>{};
    final categoryWeekTotals = <String, Map<String, int>>{};
    final macroCategoryWeekTotals = <String, Map<String, int>>{};
    final conceptMonthTotals = <String, int>{};
    final subcategoryMonthTotals = <String, int>{};
    final categoryMonthTotals = <String, int>{};
    final macroCategoryMonthTotals = <String, int>{};

    for (final macroGroup in <MacroCategoryGroup>[
      ...incomeGroups,
      ...expenseGroups,
    ]) {
      var macroMonthTotal = 0;
      final macroWeekMap = <String, int>{};

      for (final catGroup in macroGroup.categories) {
        var catMonthTotal = 0;
        final catWeekMap = <String, int>{};

        for (final subGroup in catGroup.subcategories) {
          var subMonthTotal = 0;
          final subWeekMap = <String, int>{};

          for (final week in weeks) {
            var subWeekTotal = 0;
            for (final concept in subGroup.concepts) {
              final cellTotal =
                  conceptCells[concept.id]?[week.key]?.totalCents ?? 0;
              subWeekTotal += cellTotal;
              conceptMonthTotals[concept.id] =
                  (conceptMonthTotals[concept.id] ?? 0) + cellTotal;
            }
            subWeekMap[week.key] = subWeekTotal;
            subMonthTotal += subWeekTotal;
            catWeekMap[week.key] = (catWeekMap[week.key] ?? 0) + subWeekTotal;
            macroWeekMap[week.key] =
                (macroWeekMap[week.key] ?? 0) + subWeekTotal;
          }

          subcategoryWeekTotals[subGroup.subcategory.id] = subWeekMap;
          subcategoryMonthTotals[subGroup.subcategory.id] = subMonthTotal;
          catMonthTotal += subMonthTotal;
        }

        categoryWeekTotals[catGroup.category.id] = catWeekMap;
        categoryMonthTotals[catGroup.category.id] = catMonthTotal;
        macroMonthTotal += catMonthTotal;
      }

      macroCategoryWeekTotals[macroGroup.macroCategory.id] = macroWeekMap;
      macroCategoryMonthTotals[macroGroup.macroCategory.id] = macroMonthTotal;
    }

    // Totales de resumen del mes de la matriz.
    final globalInitial = BalanceCalculator.globalInitialBalance(
      snapshot.accounts,
    );
    var monthTotalIncome = 0;
    var monthTotalExpense = 0;
    var monthTotalTransfer = 0;
    int? firstValidOpening;
    int? lastValidClosing;

    for (final week in weeks) {
      final summary = weeklySummaries[week.key];
      if (summary != null) {
        firstValidOpening ??= summary.openingBalanceCents;
        lastValidClosing = summary.closingBalanceCents;
        monthTotalIncome += summary.totalIncomeCents;
        monthTotalExpense += summary.totalExpenseCents;
        monthTotalTransfer += summary.totalTransferCents;
      }
    }

    final hasValidWeeksInMonth = firstValidOpening != null;
    final monthOpening = firstValidOpening ?? globalInitial;
    final monthClosing =
        lastValidClosing ?? (monthOpening + monthTotalIncome - monthTotalExpense);

    final realBalanceToday = BalanceCalculator.calculateRealBalanceAsOf(
      accounts: snapshot.accounts,
      startDate: startDate,
      transactions: allTransactions,
      asOfDate: today,
    );

    final projectedEndOfMonth = BalanceCalculator.calculateProjectedBalanceAsOf(
      accounts: snapshot.accounts,
      startDate: startDate,
      transactions: allTransactions,
      asOfDate: monthEndDate,
    );

    final allWeekKeys = <String>{for (final w in weeks) w.key};
    final startedWeekKeys = <String>{
      for (final w in weeks)
        if (WeekCalculator.compareDates(w.start, today) <= 0) w.key,
    };
    int actualCents(String conceptId, String weekKey) {
      final cell = conceptCells[conceptId]?[weekKey];
      if (cell == null) return 0;
      var total = 0;
      for (final tx in cell.transactions) {
        if (tx.isActual) total += tx.amountCents;
      }
      return total;
    }

    int planCents(String conceptId, String weekKey) =>
        monthPlan?.centsFor(conceptId, weekKey) ?? 0;

    MatrixModeValues aggregate(
      Set<String> included,
      int Function(String conceptId, String weekKey) valueOf,
    ) => MatrixModeValues.aggregate(
      incomeGroups: incomeGroups,
      expenseGroups: expenseGroups,
      weeks: weeks,
      includedWeekKeys: included,
      valueOf: valueOf,
    );

    return MatrixViewModel(
      month: selectedMonth,
      weeks: weeks,
      settings: snapshot.settings,
      accounts: snapshot.accounts.where((a) => !a.isArchived).toList(),
      accountsById: <String, AccountModel>{
        for (final a in snapshot.accounts) a.id: a,
      },
      recurringRulesById: <String, RecurringRuleModel>{
        for (final r in snapshot.recurringRules) r.id: r,
      },
      incomeGroups: incomeGroups,
      expenseGroups: expenseGroups,
      weeklySummaries: weeklySummaries,
      conceptCells: conceptCells,
      transferCells: transferCells,
      subcategoryWeekTotals: subcategoryWeekTotals,
      categoryWeekTotals: categoryWeekTotals,
      macroCategoryWeekTotals: macroCategoryWeekTotals,
      conceptMonthTotals: conceptMonthTotals,
      subcategoryMonthTotals: subcategoryMonthTotals,
      categoryMonthTotals: categoryMonthTotals,
      macroCategoryMonthTotals: macroCategoryMonthTotals,
      monthOpeningBalanceCents: monthOpening,
      monthTotalIncomeCents: monthTotalIncome,
      monthTotalExpenseCents: monthTotalExpense,
      monthTotalTransferCents: monthTotalTransfer,
      monthClosingBalanceCents: monthClosing,
      hasValidWeeksInMonth: hasValidWeeksInMonth,
      realBalanceTodayCents: realBalanceToday,
      projectedEndOfMonthCents: projectedEndOfMonth,
      today: today,
      monthPlan: monthPlan,
      planValues: aggregate(allWeekKeys, planCents),
      actualValues: aggregate(allWeekKeys, actualCents),
      differenceValues: aggregate(
        startedWeekKeys,
        (conceptId, weekKey) =>
            actualCents(conceptId, weekKey) - planCents(conceptId, weekKey),
      ),
    );
  });
});
