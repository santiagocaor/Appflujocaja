import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/services/recurrence_engine.dart';
import 'package:app_flujocaja/ui/widgets/quick_transaction_form.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regresión: editar "esta y las siguientes" desde una ocurrencia mensual
/// recortada a fin de mes no debe fijar la serie en ese día recortado.
void main() {
  RecurringRuleModel monthly({
    required DateTime startDate,
    int? dayOfMonth,
    RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  }) => RecurringRuleModel(
    id: 'r',
    type: TransactionType.expense,
    startDate: startDate,
    frequency: frequency,
    dayOfMonth: dayOfMonth,
    amountCents: 1000,
    description: 'Renta',
    accountId: 'acc',
    conceptId: 'con',
  );

  final day31 = monthly(startDate: DateTime(2027, 1, 31), dayOfMonth: 31);

  test('desde la ocurrencia recortada (28 Feb) conserva el día 31', () {
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 2, 28),
        previousRule: day31,
      ),
      31,
    );
    // Abril tiene 30 días: el 30 Abr también es la ocurrencia recortada.
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 4, 30),
        previousRule: day31,
      ),
      31,
    );
  });

  test('si el usuario elige otro día, se usa ese día', () {
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 2, 27),
        previousRule: day31,
      ),
      27,
    );
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 3, 30),
        previousRule: day31,
      ),
      30,
    );
  });

  test('sin regla previa mensual usa el día de la fecha de inicio', () {
    expect(monthlyDayOfMonthForRule(startDate: DateTime(2027, 2, 28)), 28);
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 2, 28),
        previousRule: monthly(
          startDate: DateTime(2027, 1, 31),
          frequency: RecurrenceFrequency.weekly,
        ),
      ),
      28,
    );
  });

  test('una serie del día 28 sigue en el 28', () {
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 2, 28),
        previousRule: monthly(startDate: DateTime(2027, 1, 28), dayOfMonth: 28),
      ),
      28,
    );
  });

  test('sin dayOfMonth usa el día de inicio de la regla previa', () {
    expect(
      monthlyDayOfMonthForRule(
        startDate: DateTime(2027, 2, 28),
        previousRule: monthly(startDate: DateTime(2027, 1, 31)),
      ),
      31,
    );
  });

  test('la serie resultante vuelve al último día de cada mes', () {
    final start = DateTime(2027, 2, 28);
    final newRule = monthly(
      startDate: start,
      dayOfMonth: monthlyDayOfMonthForRule(
        startDate: start,
        previousRule: day31,
      ),
    );
    final dates = const RecurrenceEngine()
        .generateInstances(
          rules: <RecurringRuleModel>[newRule],
          exceptions: const <RecurrenceExceptionModel>[],
          rangeStart: DateTime(2027, 2, 1),
          rangeEnd: DateTime(2027, 5, 31),
        )
        .map((t) => WeekCalculator.toIsoDate(t.date))
        .toList();
    expect(dates, <String>[
      '2027-02-28',
      '2027-03-31',
      '2027-04-30',
      '2027-05-31',
    ]);
  });
}
