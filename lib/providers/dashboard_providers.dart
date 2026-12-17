import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/month_plan_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';
import '../services/balance_calculator.dart';
import 'cashflow_providers.dart';

class AccountBalanceSummary {
  const AccountBalanceSummary({
    required this.account,
    required this.realBalanceTodayCents,
    required this.projectedEndOfMonthCents,
  });

  final AccountModel account;
  final int realBalanceTodayCents;
  final int projectedEndOfMonthCents;
}

class WeeklyChartPoint {
  const WeeklyChartPoint({
    required this.week,
    required this.incomeCents,
    required this.expenseCents,
    required this.closingBalanceCents,
    required this.isBelowThreshold,
    required this.isInSelectedMonth,
  });

  final WeekRange week;
  final int incomeCents;
  final int expenseCents;
  final int closingBalanceCents;
  final bool isBelowThreshold;
  final bool isInSelectedMonth;
}

class MacroExpenseSlice {
  const MacroExpenseSlice({
    required this.macroCategory,
    required this.totalCents,
    required this.percentage,
  });

  final MacroCategoryModel macroCategory;
  final int totalCents;
  final double percentage;
}

class BudgetAlertItem {
  const BudgetAlertItem({
    required this.concept,
    required this.subcategory,
    required this.category,
    required this.macroCategory,
    required this.period,
    required this.spentCents,
    required this.budgetCents,
    this.week,
  });

  final ConceptModel concept;
  final SubcategoryModel subcategory;
  final CategoryModel category;
  final MacroCategoryModel macroCategory;
  final BudgetPeriod period;
  final int spentCents;
  final int budgetCents;

  /// Solo presente cuando [period] == [BudgetPeriod.weekly].
  final WeekRange? week;

  double get ratio => budgetCents == 0 ? 0 : spentCents / budgetCents;
  bool get isExceeded => spentCents > budgetCents;
  int get overageCents => spentCents - budgetCents;
}

class OverdueProjectedItem {
  const OverdueProjectedItem({
    required this.transaction,
    required this.daysOverdue,
    required this.accountLabel,
    this.conceptName,
    this.subcategoryName,
    this.categoryName,
    this.macroCategoryName,
  });

  final TransactionModel transaction;
  final int daysOverdue;
  final String accountLabel;
  final String? conceptName;
  final String? subcategoryName;
  final String? categoryName;
  final String? macroCategoryName;

  String get hierarchyLabel {
    if (transaction.type == TransactionType.transfer) {
      return 'Transferencia';
    }
    final parts = <String>[
      if (macroCategoryName != null) macroCategoryName!,
      if (categoryName != null) categoryName!,
      if (subcategoryName != null &&
          (categoryName == null ||
              subcategoryName!.trim().toLowerCase() !=
                  categoryName!.trim().toLowerCase()))
        subcategoryName!,
      if (conceptName != null) conceptName!,
    ];
    return parts.isEmpty ? 'Movimiento' : parts.join(' › ');
  }
}

class LowBalanceAlertItem {
  const LowBalanceAlertItem({
    required this.week,
    required this.closingBalanceCents,
    required this.thresholdCents,
  });

  final WeekRange week;
  final int closingBalanceCents;
  final int thresholdCents;

  int get deficitCents => thresholdCents - closingBalanceCents;
}

/// Modelo de vista completo para el Dashboard (Fase 4).
class DashboardViewModel {
  const DashboardViewModel({
    required this.month,
    required this.today,
    required this.settings,
    required this.realBalanceTodayCents,
    required this.projectedEndOfMonthCents,
    required this.monthIncomeCents,
    required this.monthExpenseCents,
    required this.accountBalances,
    required this.monthWeeklyBars,
    required this.balanceTrendPoints,
    required this.expenseSlicesByMacro,
    required this.lowBalanceAlerts,
    required this.budgetAlerts,
    required this.overdueProjected,
  });

  final MatrixMonth month;
  final DateTime today;
  final AppSettingsModel settings;

  final int realBalanceTodayCents;
  final int projectedEndOfMonthCents;
  final int monthIncomeCents;
  final int monthExpenseCents;

  final List<AccountBalanceSummary> accountBalances;
  final List<WeeklyChartPoint> monthWeeklyBars;
  final List<WeeklyChartPoint> balanceTrendPoints;
  final List<MacroExpenseSlice> expenseSlicesByMacro;

  final List<LowBalanceAlertItem> lowBalanceAlerts;
  final List<BudgetAlertItem> budgetAlerts;
  final List<OverdueProjectedItem> overdueProjected;

  int get monthNetFlowCents => monthIncomeCents - monthExpenseCents;

  int get exceededBudgetCount =>
      budgetAlerts.where((item) => item.isExceeded).length;

  int get criticalAlertCount =>
      lowBalanceAlerts.length + exceededBudgetCount + overdueProjected.length;
}

/// Proveedor derivado que alimenta gráficos, saldos por cuenta y alertas del Dashboard.
final dashboardViewModelProvider = Provider<AsyncValue<DashboardViewModel>>((
  ref,
) {
  final snapshotAsync = ref.watch(cashFlowDataProvider);
  final selectedMonth = ref.watch(selectedMatrixMonthProvider);
  final engine = ref.watch(recurrenceEngineProvider);
  final today = ref.watch(todayProvider);

  return snapshotAsync.whenData((snapshot) {
    final startDate = snapshot.settings.startDate;
    final threshold = snapshot.settings.lowBalanceThresholdCents;

    final monthWeeks = WeekCalculator.weeksForMatrixMonth(
      selectedMonth.year,
      selectedMonth.month,
    );
    final monthEndDate = monthWeeks.last.end;

    // Horizonte extendido: semanas del mes seleccionado + 4 semanas futuras para
    // visualizar tendencia de liquidez y anticipar alertas de saldo bajo.
    final horizonEndDate = WeekCalculator.addDays(monthEndDate, 28);
    final calcThroughDate =
        WeekCalculator.compareDates(horizonEndDate, today) >= 0
        ? horizonEndDate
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

    // Saldos individuales por cuenta (real a hoy y proyectado fin de mes)
    final realByAccount = BalanceCalculator.calculateAccountBalancesAsOf(
      accounts: snapshot.accounts,
      startDate: startDate,
      transactions: allTransactions,
      asOfDate: today,
      onlyActual: true,
    );
    final projectedByAccount = BalanceCalculator.calculateAccountBalancesAsOf(
      accounts: snapshot.accounts,
      startDate: startDate,
      transactions: allTransactions,
      asOfDate: monthEndDate,
      onlyActual: false,
    );

    final accountBalances = snapshot.accounts
        .where((a) => !a.isArchived)
        .map(
          (a) => AccountBalanceSummary(
            account: a,
            realBalanceTodayCents: realByAccount[a.id] ?? a.initialBalanceCents,
            projectedEndOfMonthCents:
                projectedByAccount[a.id] ?? a.initialBalanceCents,
          ),
        )
        .toList();

    // Puntos de gráfico de barras del mes seleccionado
    var monthIncome = 0;
    var monthExpense = 0;
    final monthWeeklyBars = <WeeklyChartPoint>[];
    final selectedMonthWeekKeys = <String>{for (final w in monthWeeks) w.key};

    for (final week in monthWeeks) {
      final summary = weeklySummaries[week.key];
      final inc = summary?.totalIncomeCents ?? 0;
      final exp = summary?.totalExpenseCents ?? 0;
      final closing = summary?.closingBalanceCents ?? 0;
      monthIncome += inc;
      monthExpense += exp;
      monthWeeklyBars.add(
        WeeklyChartPoint(
          week: week,
          incomeCents: inc,
          expenseCents: exp,
          closingBalanceCents: closing,
          isBelowThreshold: summary != null && closing < threshold,
          isInSelectedMonth: true,
        ),
      );
    }

    // Serie de evolución de Saldo Final (mes seleccionado + 4 semanas siguientes)
    final trendWeeks = WeekCalculator.weeksBetween(
      monthWeeks.first.start,
      horizonEndDate,
    );
    final balanceTrendPoints = <WeeklyChartPoint>[];
    final lowBalanceAlerts = <LowBalanceAlertItem>[];

    for (final week in trendWeeks) {
      final summary = weeklySummaries[week.key];
      if (summary == null) continue; // Semana anterior a startDate
      final isBelow = summary.closingBalanceCents < threshold;
      balanceTrendPoints.add(
        WeeklyChartPoint(
          week: week,
          incomeCents: summary.totalIncomeCents,
          expenseCents: summary.totalExpenseCents,
          closingBalanceCents: summary.closingBalanceCents,
          isBelowThreshold: isBelow,
          isInSelectedMonth: selectedMonthWeekKeys.contains(week.key),
        ),
      );
      if (isBelow) {
        lowBalanceAlerts.add(
          LowBalanceAlertItem(
            week: week,
            closingBalanceCents: summary.closingBalanceCents,
            thresholdCents: threshold,
          ),
        );
      }
    }

    // Mapas de jerarquía de 4 niveles para distribución de gastos, presupuestos y vencidos
    final macroById = <String, MacroCategoryModel>{
      for (final m in snapshot.macroCategories) m.id: m,
    };
    final catById = <String, CategoryModel>{
      for (final c in snapshot.categories) c.id: c,
    };
    final subById = <String, SubcategoryModel>{
      for (final s in snapshot.subcategories) s.id: s,
    };
    final conceptById = <String, ConceptModel>{
      for (final c in snapshot.concepts) c.id: c,
    };
    final accountById = <String, AccountModel>{
      for (final a in snapshot.accounts) a.id: a,
    };

    // Totales de gastos por Concepto (por semana y mes) y por Macro-categoría (mes)
    final conceptWeekTotals = <String, Map<String, int>>{};
    final conceptMonthTotals = <String, int>{};
    final expenseByMacro = <String, int>{};

    for (final tx in allTransactions) {
      if (WeekCalculator.compareDates(tx.date, startDate) < 0) continue;
      final weekKey = WeekCalculator.periodKeyForDate(tx.date);
      if (!selectedMonthWeekKeys.contains(weekKey)) continue;
      if (tx.conceptId == null) continue;
      if (tx.type != TransactionType.expense) continue;

      final conceptId = tx.conceptId!;
      final byWeek = conceptWeekTotals.putIfAbsent(
        conceptId,
        () => <String, int>{},
      );
      byWeek[weekKey] = (byWeek[weekKey] ?? 0) + tx.amountCents;
      conceptMonthTotals[conceptId] =
          (conceptMonthTotals[conceptId] ?? 0) + tx.amountCents;

      final concept = conceptById[conceptId];
      final sub = concept == null ? null : subById[concept.subcategoryId];
      final cat = sub == null ? null : catById[sub.categoryId];
      final macroId = cat?.macroCategoryId;
      if (macroId != null && macroById.containsKey(macroId)) {
        expenseByMacro[macroId] =
            (expenseByMacro[macroId] ?? 0) + tx.amountCents;
      }
    }

    // Distribución de gastos del mes por Macro-categoría
    final totalCategorizedExpenses = expenseByMacro.values.fold<int>(
      0,
      (sum, v) => sum + v,
    );
    final expenseSlicesByMacro = <MacroExpenseSlice>[];
    for (final entry in expenseByMacro.entries) {
      if (entry.value <= 0) continue;
      final macro = macroById[entry.key];
      if (macro == null) continue;
      final pct = totalCategorizedExpenses == 0
          ? 0.0
          : (entry.value * 100.0) / totalCategorizedExpenses;
      expenseSlicesByMacro.add(
        MacroExpenseSlice(
          macroCategory: macro,
          totalCents: entry.value,
          percentage: pct,
        ),
      );
    }
    expenseSlicesByMacro.sort((a, b) => b.totalCents.compareTo(a.totalCents));

    // Alertas de presupuesto (semanal y mensual) para conceptos activos con >= 85%
    const nearLimitThreshold = 0.85;
    final budgetAlerts = <BudgetAlertItem>[];
    for (final concept in snapshot.concepts) {
      if (concept.isArchived) continue;
      final budget = concept.budgetCents;
      final period = concept.budgetPeriod;
      if (budget == null || budget <= 0 || period == null) continue;

      final sub = subById[concept.subcategoryId];
      final cat = sub == null ? null : catById[sub.categoryId];
      final macro = cat == null ? null : macroById[cat.macroCategoryId];
      if (sub == null ||
          cat == null ||
          macro == null ||
          macro.type != MacroCategoryType.expense ||
          sub.isArchived ||
          cat.isArchived ||
          macro.isArchived) {
        continue;
      }

      if (period == BudgetPeriod.monthly) {
        final spent = conceptMonthTotals[concept.id] ?? 0;
        if (spent / budget >= nearLimitThreshold) {
          budgetAlerts.add(
            BudgetAlertItem(
              concept: concept,
              subcategory: sub,
              category: cat,
              macroCategory: macro,
              period: BudgetPeriod.monthly,
              spentCents: spent,
              budgetCents: budget,
            ),
          );
        }
      } else {
        for (final week in monthWeeks) {
          // Proporcional a los días en semanas recortadas al límite del mes.
          final weekBudget = concept.weeklyBudgetCentsFor(week) ?? budget;
          if (weekBudget <= 0) continue;
          final spent = conceptWeekTotals[concept.id]?[week.key] ?? 0;
          if (spent / weekBudget >= nearLimitThreshold) {
            budgetAlerts.add(
              BudgetAlertItem(
                concept: concept,
                subcategory: sub,
                category: cat,
                macroCategory: macro,
                period: BudgetPeriod.weekly,
                week: week,
                spentCents: spent,
                budgetCents: weekBudget,
              ),
            );
          }
        }
      }
    }
    budgetAlerts.sort((a, b) {
      if (a.isExceeded != b.isExceeded) {
        return a.isExceeded ? -1 : 1;
      }
      return b.ratio.compareTo(a.ratio);
    });

    // Proyectados vencidos: cualquier movimiento projected con startDate <= date < today
    final overdueProjected = <OverdueProjectedItem>[];
    for (final tx in allTransactions) {
      if (!tx.isProjected) continue;
      if (WeekCalculator.compareDates(tx.date, startDate) < 0) continue;
      if (WeekCalculator.compareDates(tx.date, today) >= 0) continue;

      final days = WeekCalculator.daysBetween(tx.date, today);
      final sourceName = accountById[tx.accountId]?.name ?? 'Cuenta';
      final destName = tx.destinationAccountId == null
          ? null
          : accountById[tx.destinationAccountId!]?.name;
      final accountLabel = destName != null
          ? '$sourceName → $destName'
          : sourceName;

      final concept = tx.conceptId == null ? null : conceptById[tx.conceptId!];
      final sub = concept == null ? null : subById[concept.subcategoryId];
      final cat = sub == null ? null : catById[sub.categoryId];
      final macro = cat == null ? null : macroById[cat.macroCategoryId];

      overdueProjected.add(
        OverdueProjectedItem(
          transaction: tx,
          daysOverdue: days,
          accountLabel: accountLabel,
          conceptName: concept?.name,
          subcategoryName: sub?.name,
          categoryName: cat?.name,
          macroCategoryName: macro?.name,
        ),
      );
    }
    overdueProjected.sort(
      (a, b) => WeekCalculator.compareDates(
        a.transaction.date,
        b.transaction.date,
      ),
    );

    return DashboardViewModel(
      month: selectedMonth,
      today: today,
      settings: snapshot.settings,
      realBalanceTodayCents: realBalanceToday,
      projectedEndOfMonthCents: projectedEndOfMonth,
      monthIncomeCents: monthIncome,
      monthExpenseCents: monthExpense,
      accountBalances: List<AccountBalanceSummary>.unmodifiable(accountBalances),
      monthWeeklyBars: List<WeeklyChartPoint>.unmodifiable(monthWeeklyBars),
      balanceTrendPoints: List<WeeklyChartPoint>.unmodifiable(
        balanceTrendPoints,
      ),
      expenseSlicesByMacro: List<MacroExpenseSlice>.unmodifiable(
        expenseSlicesByMacro,
      ),
      lowBalanceAlerts: List<LowBalanceAlertItem>.unmodifiable(lowBalanceAlerts),
      budgetAlerts: List<BudgetAlertItem>.unmodifiable(budgetAlerts),
      overdueProjected: List<OverdueProjectedItem>.unmodifiable(overdueProjected),
    );
  });
});

/// Plan contra real de una Macro-categoría en lo que va del mes.
class MacroPlanVsActual {
  const MacroPlanVsActual({
    required this.macroCategory,
    required this.planToDateCents,
    required this.actualToDateCents,
    required this.planMonthCents,
  });

  final MacroCategoryModel macroCategory;

  /// Plan de las semanas que ya empezaron.
  final int planToDateCents;

  /// Realizado en las semanas que ya empezaron.
  final int actualToDateCents;

  /// Plan del mes completo.
  final int planMonthCents;

  bool get isIncome => macroCategory.type == MacroCategoryType.income;
  int get differenceCents => actualToDateCents - planToDateCents;

  /// Más ingreso o menos gasto que lo planeado.
  bool get isFavorable => isIncome ? differenceCents > 0 : differenceCents < 0;
}

/// Concepto con desviación (Real − Plan) en las semanas ya iniciadas.
class ConceptDeviation {
  const ConceptDeviation({
    required this.concept,
    required this.macroCategory,
    required this.planToDateCents,
    required this.actualToDateCents,
  });

  final ConceptModel concept;
  final MacroCategoryModel macroCategory;
  final int planToDateCents;
  final int actualToDateCents;

  bool get isIncome => macroCategory.type == MacroCategoryType.income;
  int get differenceCents => actualToDateCents - planToDateCents;
  bool get isFavorable => isIncome ? differenceCents > 0 : differenceCents < 0;
}

/// Comparación plan vs real del mes seleccionado para el Dashboard.
class PlanVsActualViewModel {
  const PlanVsActualViewModel({
    required this.month,
    required this.plan,
    required this.startedWeekCount,
    required this.weekCount,
    required this.macroRows,
    required this.topDeviations,
  });

  /// Cantidad máxima de conceptos en [topDeviations].
  static const int maxDeviations = 5;

  final MatrixMonth month;
  final MonthPlanModel? plan;

  /// Semanas del mes que ya empezaron (las que entran en la comparación).
  final int startedWeekCount;
  final int weekCount;
  final List<MacroPlanVsActual> macroRows;

  /// Mayores desviaciones absolutas, de mayor a menor.
  final List<ConceptDeviation> topDeviations;
}

/// Deriva la comparación plan vs real de [matrixViewModelProvider] para usar
/// exactamente los mismos montos que la matriz en modo Plan / Real.
final planVsActualProvider = Provider<AsyncValue<PlanVsActualViewModel>>((
  ref,
) {
  return ref.watch(matrixViewModelProvider).whenData((vm) {
    final started = vm.differenceValues.includedWeekKeys;

    int sumStarted(Map<String, int>? byWeek) {
      if (byWeek == null) return 0;
      var total = 0;
      for (final entry in byWeek.entries) {
        if (started.contains(entry.key)) total += entry.value;
      }
      return total;
    }

    final macroRows = <MacroPlanVsActual>[];
    final deviations = <ConceptDeviation>[];
    for (final group in <MacroCategoryGroup>[
      ...vm.incomeGroups,
      ...vm.expenseGroups,
    ]) {
      final macro = group.macroCategory;
      final row = MacroPlanVsActual(
        macroCategory: macro,
        planToDateCents: sumStarted(vm.planValues.macroCategoryWeek[macro.id]),
        actualToDateCents: sumStarted(
          vm.actualValues.macroCategoryWeek[macro.id],
        ),
        planMonthCents: vm.planValues.macroCategoryMonth[macro.id] ?? 0,
      );
      if (row.planMonthCents != 0 || row.actualToDateCents != 0) {
        macroRows.add(row);
      }
      for (final cat in group.categories) {
        for (final sub in cat.subcategories) {
          for (final concept in sub.concepts) {
            final deviation = ConceptDeviation(
              concept: concept,
              macroCategory: macro,
              planToDateCents: sumStarted(
                vm.planValues.conceptWeek[concept.id],
              ),
              actualToDateCents: sumStarted(
                vm.actualValues.conceptWeek[concept.id],
              ),
            );
            if (deviation.differenceCents != 0) deviations.add(deviation);
          }
        }
      }
    }
    deviations.sort(
      (a, b) => b.differenceCents.abs().compareTo(a.differenceCents.abs()),
    );

    return PlanVsActualViewModel(
      month: vm.month,
      plan: vm.monthPlan,
      startedWeekCount: started.length,
      weekCount: vm.weeks.length,
      macroRows: List<MacroPlanVsActual>.unmodifiable(macroRows),
      topDeviations: List<ConceptDeviation>.unmodifiable(
        deviations.take(PlanVsActualViewModel.maxDeviations),
      ),
    );
  });
});
