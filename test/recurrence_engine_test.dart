import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/services/recurrence_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = RecurrenceEngine();

  group('RecurrenceEngine', () {
    test('genera instancias semanales dentro del rango solicitado', () {
      final rule = RecurringRuleModel(
        id: 'r_weekly',
        type: TransactionType.expense,
        startDate: DateTime(2026, 12, 7),
        frequency: RecurrenceFrequency.weekly,
        amountCents: Money.fromDollars(100000),
        description: 'Supermercado',
        accountId: 'acc_1',
        conceptId: 'sub_1',
      );

      final result = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 12, 7),
        rangeEnd: DateTime(2026, 12, 28),
      );

      expect(result.map((t) => t.date).toList(), <DateTime>[
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 28),
      ]);
      expect(result.every((t) => t.recurringRuleId == 'r_weekly'), isTrue);
    });

    test('genera instancias quincenales (cada 14 días)', () {
      final rule = RecurringRuleModel(
        id: 'r_biweekly',
        type: TransactionType.income,
        startDate: DateTime(2026, 11, 2),
        frequency: RecurrenceFrequency.biweekly,
        amountCents: Money.fromDollars(2000000),
        description: 'Salario',
        accountId: 'acc_1',
        conceptId: 'sub_salary',
      );

      // Noviembre 2026 (mes matriz: 02 Nov .. 06 Dic, 5 semanas) recibe 3 pagos
      final result = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 11, 2),
        rangeEnd: DateTime(2026, 12, 6),
      );

      expect(result.map((t) => t.date).toList(), <DateTime>[
        DateTime(2026, 11, 2),
        DateTime(2026, 11, 16),
        DateTime(2026, 11, 30),
      ]);
    });

    test('mensual día 31 usa último día en febrero (28 en no bisiesto, 29 en bisiesto) y abril (30)', () {
      final ruleNonLeap = RecurringRuleModel(
        id: 'r_monthly_31',
        type: TransactionType.expense,
        startDate: DateTime(2026, 1, 31),
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 31,
        amountCents: Money.fromDollars(500000),
        description: 'Cuota mensual',
        accountId: 'acc_1',
        conceptId: 'sub_1',
      );

      final nonLeapInstances = engine.generateInstances(
        rules: <RecurringRuleModel>[ruleNonLeap],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 1, 1),
        rangeEnd: DateTime(2026, 4, 30),
      );

      expect(nonLeapInstances.map((t) => t.date).toList(), <DateTime>[
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
        DateTime(2026, 4, 30),
      ]);

      final ruleLeap = ruleNonLeap.copyWith(
        id: 'r_monthly_31_leap',
        startDate: DateTime(2028, 1, 31),
      );

      final leapInstances = engine.generateInstances(
        rules: <RecurringRuleModel>[ruleLeap],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2028, 1, 1),
        rangeEnd: DateTime(2028, 3, 31),
      );

      expect(leapInstances.map((t) => t.date).toList(), <DateTime>[
        DateTime(2028, 1, 31),
        DateTime(2028, 2, 29),
        DateTime(2028, 3, 31),
      ]);
    });

    test('cada X días y respeto de fecha de fin (endDate) y maxOccurrences', () {
      final ruleWithEndDate = RecurringRuleModel(
        id: 'r_every_10',
        type: TransactionType.expense,
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 25),
        frequency: RecurrenceFrequency.everyXDays,
        intervalDays: 10,
        amountCents: Money.fromDollars(50000),
        description: 'Recarga cada 10 días',
        accountId: 'acc_1',
        conceptId: 'sub_1',
      );

      final byEndDate = engine.generateInstances(
        rules: <RecurringRuleModel>[ruleWithEndDate],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 12, 1),
        rangeEnd: DateTime(2027, 1, 31),
      );

      expect(byEndDate.map((t) => t.date).toList(), <DateTime>[
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 11),
        DateTime(2026, 12, 21),
      ]);

      final ruleWithMax = ruleWithEndDate.copyWith(
        id: 'r_max_2',
        clearEndDate: true,
        maxOccurrences: 2,
      );

      final byMax = engine.generateInstances(
        rules: <RecurringRuleModel>[ruleWithMax],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 12, 1),
        rangeEnd: DateTime(2027, 1, 31),
      );

      expect(byMax.length, 2);
      expect(byMax.last.date, DateTime(2026, 12, 11));
    });

    test('aplica excepción deleted y excepción modified (incluyendo cambio de estado, monto y fecha) sin romper la serie', () {
      final rule = RecurringRuleModel(
        id: 'r_weekly_ex',
        type: TransactionType.expense,
        startDate: DateTime(2026, 12, 7),
        frequency: RecurrenceFrequency.weekly,
        amountCents: Money.fromDollars(200000),
        description: 'Mercado',
        accountId: 'acc_1',
        conceptId: 'sub_1',
      );

      final exceptions = <RecurrenceExceptionModel>[
        RecurrenceExceptionModel(
          id: 'ex_del',
          ruleId: 'r_weekly_ex',
          originalDate: DateTime(2026, 12, 14),
          exceptionType: RecurrenceExceptionType.deleted,
        ),
        RecurrenceExceptionModel(
          id: 'ex_mod',
          ruleId: 'r_weekly_ex',
          originalDate: DateTime(2026, 12, 21),
          exceptionType: RecurrenceExceptionType.modified,
          overrideDate: DateTime(2026, 12, 22),
          overrideAmountCents: Money.fromDollars(275000),
          overrideDescription: 'Mercado navideño',
          overrideStatus: TransactionStatus.actual,
        ),
      ];

      final result = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: exceptions,
        rangeStart: DateTime(2026, 12, 7),
        rangeEnd: DateTime(2026, 12, 28),
      );

      // 14 Dic eliminada -> quedan 3 instancias: 7 Dic, 22 Dic (modificada) y 28 Dic
      expect(result.length, 3);
      expect(result[0].date, DateTime(2026, 12, 7));
      expect(result[0].amountCents, Money.fromDollars(200000));
      expect(result[0].status, TransactionStatus.projected);

      expect(result[1].date, DateTime(2026, 12, 22));
      expect(result[1].originalOccurrenceDate, DateTime(2026, 12, 21));
      expect(result[1].amountCents, Money.fromDollars(275000));
      expect(result[1].description, 'Mercado navideño');
      expect(result[1].status, TransactionStatus.actual);

      expect(result[2].date, DateTime(2026, 12, 28));
      expect(result[2].amountCents, Money.fromDollars(200000));
      expect(result[2].status, TransactionStatus.projected);
    });

    test('genera instancias semiMonthly (quincenal fijo: 1 y 15, o 15 y 30 ajustando febrero)', () {
      final rule1And15 = RecurringRuleModel(
        id: 'r_semi_1_15',
        type: TransactionType.income,
        startDate: DateTime(2026, 12, 1),
        frequency: RecurrenceFrequency.semiMonthly,
        dayOfMonth: 1,
        secondDayOfMonth: 15,
        amountCents: Money.fromDollars(2100),
        description: 'Nómina 1 y 15',
        accountId: 'acc_1',
        conceptId: 'concept_salary',
      );

      final res1And15 = engine.generateInstances(
        rules: <RecurringRuleModel>[rule1And15],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 12, 1),
        rangeEnd: DateTime(2027, 1, 31),
      );

      expect(res1And15.map((t) => t.date).toList(), <DateTime>[
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 15),
        DateTime(2027, 1, 1),
        DateTime(2027, 1, 15),
      ]);

      final rule15And30 = RecurringRuleModel(
        id: 'r_semi_15_30',
        type: TransactionType.income,
        startDate: DateTime(2027, 1, 15),
        frequency: RecurrenceFrequency.semiMonthly,
        dayOfMonth: 15,
        secondDayOfMonth: 30,
        amountCents: Money.fromDollars(2100),
        description: 'Nómina 15 y fin de mes',
        accountId: 'acc_1',
        conceptId: 'concept_salary',
      );

      final res15And30 = engine.generateInstances(
        rules: <RecurringRuleModel>[rule15And30],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2027, 1, 1),
        rangeEnd: DateTime(2027, 3, 31),
      );

      // En febrero 2027 (no bisiesto), día 30 se ajusta al 28 de febrero.
      expect(res15And30.map((t) => t.date).toList(), <DateTime>[
        DateTime(2027, 1, 15),
        DateTime(2027, 1, 30),
        DateTime(2027, 2, 15),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 15),
        DateTime(2027, 3, 30),
      ]);
    });
  });
}
