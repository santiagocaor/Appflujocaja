import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regresión: al cortar una serie ("esta y las siguientes"), una ocurrencia
/// posterior al corte que fue adelantada a una fecha anterior al corte no debe
/// desaparecer.
void main() {
  const ruleId = 'rule_split_probe';
  final today = DateTime(2026, 12, 14);

  late InMemoryCashFlowRepository repo;
  late ProviderContainer container;
  late CashFlowDataNotifier notifier;
  late RecurringRuleModel rule;

  setUp(() async {
    final seed = MockSeedService.createSeedData(referenceToday: today);
    repo = InMemoryCashFlowRepository(initialData: seed);
    container = ProviderContainer(
      overrides: <Override>[
        todayProvider.overrideWithValue(today),
        cashFlowRepositoryProvider.overrideWithValue(repo),
      ],
    );
    await container.read(cashFlowDataProvider.future);
    notifier = container.read(cashFlowDataProvider.notifier);

    // Semanal los lunes: 4, 11, 18, 25 Ene 2027, 1 Feb...
    rule = RecurringRuleModel(
      id: ruleId,
      type: TransactionType.expense,
      startDate: DateTime(2027, 1, 4),
      frequency: RecurrenceFrequency.weekly,
      amountCents: 1000,
      description: 'Serie de prueba',
      accountId: seed.accounts.first.id,
      conceptId: seed.concepts.first.id,
    );
    await notifier.addRecurringRule(rule);
  });

  tearDown(() => container.dispose());

  Future<void> moveOccurrence(DateTime original, DateTime to) {
    return notifier.saveRecurrenceException(
      RecurrenceExceptionModel(
        id: 'exc_${ruleId}_${WeekCalculator.toIsoDate(original)}',
        ruleId: ruleId,
        originalDate: original,
        exceptionType: RecurrenceExceptionType.modified,
        overrideDate: to,
        overrideAmountCents: 4321,
        overrideStatus: TransactionStatus.actual,
      ),
    );
  }

  /// Fechas visibles de la serie (instancias recurrentes o movimientos únicos
  /// desprendidos de ella) entre Dic 2026 y Mar 2027.
  List<String> visibleDates() {
    final snapshot = container.read(cashFlowDataProvider).requireValue;
    final instances = container
        .read(recurrenceEngineProvider)
        .generateInstances(
          rules: snapshot.recurringRules,
          exceptions: snapshot.recurrenceExceptions,
          rangeStart: DateTime(2026, 12, 1),
          rangeEnd: DateTime(2027, 3, 31),
        )
        .where((t) => t.recurringRuleId == ruleId)
        .toList();
    final standalone = snapshot.transactions.where(
      (t) => t.id.startsWith('tx_exc_$ruleId'),
    );
    return <String>[
      for (final t in <TransactionModel>[...instances, ...standalone])
        WeekCalculator.toIsoDate(t.date),
    ]..sort();
  }

  Future<void> expectRepoMatchesState() async {
    final persisted = await repo.loadSnapshot();
    final inState = container.read(cashFlowDataProvider).requireValue;
    expect(
      persisted.transactions.map((t) => t.id).toSet(),
      inState.transactions.map((t) => t.id).toSet(),
    );
    expect(
      persisted.recurrenceExceptions.map((e) => e.id).toSet(),
      inState.recurrenceExceptions.map((e) => e.id).toSet(),
    );
  }

  test('eliminar "esta y las siguientes" conserva una ocurrencia adelantada '
      'antes del corte como movimiento único', () async {
    await moveOccurrence(DateTime(2027, 1, 25), DateTime(2027, 1, 6));
    expect(visibleDates(), contains('2027-01-06'));

    await notifier.deleteRecurringThisAndFollowing(
      originalRule: rule,
      occurrenceOriginalDate: DateTime(2027, 1, 18),
    );

    expect(visibleDates(), <String>['2027-01-04', '2027-01-06', '2027-01-11']);

    final snapshot = container.read(cashFlowDataProvider).requireValue;
    final detached = snapshot.transactions.singleWhere(
      (t) => t.id == 'tx_exc_${ruleId}_2027-01-25',
    );
    expect(detached.isRecurringInstance, isFalse);
    expect(detached.originalOccurrenceDate, isNull);
    expect(detached.date, DateTime(2027, 1, 6));
    expect(detached.amountCents, 4321);
    expect(detached.status, TransactionStatus.actual);
    expect(
      snapshot.recurrenceExceptions.where((e) => e.ruleId == ruleId),
      isEmpty,
    );
    await expectRepoMatchesState();
  });

  test('editar "esta y las siguientes" conserva una ocurrencia adelantada '
      'antes del corte como movimiento único', () async {
    await moveOccurrence(DateTime(2027, 1, 25), DateTime(2027, 1, 6));

    final newRule = rule.copyWith(
      id: 'rule_split_probe_new',
      startDate: DateTime(2027, 1, 18),
      amountCents: 2000,
    );
    await notifier.editRecurringThisAndFollowing(
      originalRule: rule,
      occurrenceOriginalDate: DateTime(2027, 1, 18),
      newRule: newRule,
    );

    final snapshot = container.read(cashFlowDataProvider).requireValue;
    expect(
      snapshot.transactions.where((t) => t.id == 'tx_exc_${ruleId}_2027-01-25'),
      hasLength(1),
    );
    final newInstances = container
        .read(recurrenceEngineProvider)
        .generateInstances(
          rules: snapshot.recurringRules
              .where((r) => r.id == newRule.id)
              .toList(),
          exceptions: snapshot.recurrenceExceptions,
          rangeStart: DateTime(2027, 1, 1),
          rangeEnd: DateTime(2027, 1, 31),
        );
    // El pago del 25 Ene ya se adelantó al 6 Ene (movimiento único): la regla
    // nueva no debe volver a generarlo el 25 Ene.
    expect(newInstances.map((t) => WeekCalculator.toIsoDate(t.date)), <String>[
      '2027-01-18',
    ]);
    await expectRepoMatchesState();
  });

  test('editar "esta y las siguientes" sin ocurrencias previas conserva la '
      'adelantada sin duplicarla en la regla actualizada', () async {
    await moveOccurrence(DateTime(2027, 1, 25), DateTime(2027, 1, 2));

    await notifier.editRecurringThisAndFollowing(
      originalRule: rule,
      occurrenceOriginalDate: DateTime(2027, 1, 4),
      newRule: rule.copyWith(id: 'ignored_id', amountCents: 2000),
    );

    // La regla se actualiza en sitio (mismo id): 4, 11, 18 Ene y 1 Feb...;
    // el 25 Ene queda solo como movimiento único el 2 Ene.
    final dates = visibleDates();
    expect(dates, contains('2027-01-02'));
    expect(dates, isNot(contains('2027-01-25')));
    expect(dates.where((d) => d.startsWith('2027-01')), <String>[
      '2027-01-02',
      '2027-01-04',
      '2027-01-11',
      '2027-01-18',
    ]);
    await expectRepoMatchesState();
  });

  test('eliminar "esta y las siguientes" desde la ocurrencia adelantada la '
      'elimina (no se conserva)', () async {
    await moveOccurrence(DateTime(2027, 1, 25), DateTime(2027, 1, 6));

    await notifier.deleteRecurringThisAndFollowing(
      originalRule: rule,
      occurrenceOriginalDate: DateTime(2027, 1, 25),
    );

    expect(visibleDates(), <String>['2027-01-04', '2027-01-11', '2027-01-18']);
    final snapshot = container.read(cashFlowDataProvider).requireValue;
    expect(
      snapshot.transactions.where((t) => t.id.startsWith('tx_exc_$ruleId')),
      isEmpty,
    );
    await expectRepoMatchesState();
  });

  test('eliminar desde la primera ocurrencia borra la regla pero conserva la '
      'ocurrencia adelantada antes de su inicio', () async {
    await moveOccurrence(DateTime(2027, 1, 25), DateTime(2027, 1, 2));

    await notifier.deleteRecurringThisAndFollowing(
      originalRule: rule,
      occurrenceOriginalDate: DateTime(2027, 1, 4),
    );

    final snapshot = container.read(cashFlowDataProvider).requireValue;
    expect(snapshot.recurringRules.where((r) => r.id == ruleId), isEmpty);
    expect(visibleDates(), <String>['2027-01-02']);
    await expectRepoMatchesState();
  });
}
