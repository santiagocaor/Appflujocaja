import '../core/utils/week_calculator.dart';
import '../models/month_plan_model.dart';
import '../models/transaction_model.dart';
import '../repositories/cash_flow_repository.dart';
import 'recurrence_engine.dart';

/// Funciones puras para tomar la foto del plan mensual ([MonthPlanModel]).
class MonthPlanService {
  const MonthPlanService._();

  /// Calcula el plan del mes [year]/[month] con los datos actuales: por
  /// Concepto y tramo semanal, la suma de todos los movimientos (proyectados y
  /// realizados, incluidas las ocurrencias de recurrencias). Igual que la
  /// matriz, ignora los movimientos anteriores a la fecha de inicio y las
  /// transferencias.
  static MonthPlanModel capture({
    required CashFlowSnapshot snapshot,
    required RecurrenceEngine engine,
    required int year,
    required int month,
    required DateTime capturedOn,
  }) {
    final weeks = WeekCalculator.weeksForMatrixMonth(year, month);
    final startDate = snapshot.settings.startDate;
    final monthStart = weeks.first.start;
    final monthEnd = weeks.last.end;
    final cells = <String, Map<String, int>>{};

    if (WeekCalculator.compareDates(monthEnd, startDate) >= 0) {
      final rangeStart = WeekCalculator.compareDates(monthStart, startDate) >= 0
          ? monthStart
          : startDate;
      final instances = engine.generateInstances(
        rules: snapshot.recurringRules,
        exceptions: snapshot.recurrenceExceptions,
        rangeStart: rangeStart,
        rangeEnd: monthEnd,
      );
      for (final tx in <TransactionModel>[
        ...snapshot.transactions,
        ...instances,
      ]) {
        if (tx.type == TransactionType.transfer || tx.conceptId == null) {
          continue;
        }
        if (WeekCalculator.compareDates(tx.date, rangeStart) < 0 ||
            WeekCalculator.compareDates(tx.date, monthEnd) > 0) {
          continue;
        }
        final weekKey = WeekCalculator.periodKeyForDate(tx.date);
        final byWeek = cells.putIfAbsent(tx.conceptId!, () => <String, int>{});
        byWeek[weekKey] = (byWeek[weekKey] ?? 0) + tx.amountCents;
      }
    }

    return MonthPlanModel(
      year: year,
      month: month,
      capturedOn: capturedOn,
      conceptWeekCents: cells,
    );
  }

  /// Plan guardado para el mes, si existe.
  static MonthPlanModel? planFor(
    List<MonthPlanModel> plans,
    int year,
    int month,
  ) {
    final id = MonthPlanModel.idFor(year, month);
    for (final plan in plans) {
      if (plan.id == id) return plan;
    }
    return null;
  }

  /// Indica si al abrir la app en [today] hay que fijar automáticamente el
  /// plan de su mes: todavía no existe y el mes no termina antes de la fecha
  /// de inicio de la proyección.
  static bool needsAutoCapture(CashFlowSnapshot snapshot, DateTime today) {
    if (planFor(snapshot.monthPlans, today.year, today.month) != null) {
      return false;
    }
    final monthEnd = DateTime(today.year, today.month + 1, 0);
    return WeekCalculator.compareDates(monthEnd, snapshot.settings.startDate) >=
        0;
  }
}
