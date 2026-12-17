import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/providers/dashboard_providers.dart';
import 'package:app_flujocaja/repositories/cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Las semanas recortadas al límite del mes reciben un presupuesto semanal
/// proporcional a sus días (presupuesto × días / 7).
void main() {
  // Diciembre 2026: 01-06 (6 días), 07-13, 14-20, 21-27 (7) y 28-31 (4 días).
  final weeks = WeekCalculator.weeksForMatrixMonth(2026, 12);
  final firstWeek = weeks.first; // 01-06 Dic
  final fullWeek = weeks[1]; // 07-13 Dic
  final lastWeek = weeks.last; // 28-31 Dic

  const weekly = ConceptModel(
    id: 'c',
    subcategoryId: 's',
    name: 'Mercado',
    budgetCents: 70000, // CA$700 / semana = CA$100 por día
    budgetPeriod: BudgetPeriod.weekly,
  );

  group('WeekRange.dayCount', () {
    test('cuenta los días de cada tramo de Diciembre 2026', () {
      expect(weeks.map((w) => w.dayCount), <int>[6, 7, 7, 7, 4]);
    });

    test('un tramo de un solo día', () {
      // Noviembre 2026 empieza en domingo: el primer tramo es 01 Nov.
      expect(WeekCalculator.weeksForMatrixMonth(2026, 11).first.dayCount, 1);
    });
  });

  group('ConceptModel.weeklyBudgetCentsFor', () {
    test('semana completa recibe el presupuesto entero', () {
      expect(weekly.weeklyBudgetCentsFor(fullWeek), 70000);
    });

    test('semanas recortadas reciben la parte proporcional', () {
      expect(weekly.weeklyBudgetCentsFor(firstWeek), 60000); // 6 días
      expect(weekly.weeklyBudgetCentsFor(lastWeek), 40000); // 4 días
    });

    test('redondea al centavo más cercano', () {
      const odd = ConceptModel(
        id: 'c',
        subcategoryId: 's',
        name: 'x',
        budgetCents: 23000, // CA$230
        budgetPeriod: BudgetPeriod.weekly,
      );
      // 23000 × 4 / 7 = 13142.857… -> 13143
      expect(odd.weeklyBudgetCentsFor(lastWeek), 13143);
      // 23000 × 6 / 7 = 19714.285… -> 19714
      expect(odd.weeklyBudgetCentsFor(firstWeek), 19714);
    });

    test('sin presupuesto semanal devuelve null', () {
      const monthly = ConceptModel(
        id: 'c',
        subcategoryId: 's',
        name: 'x',
        budgetCents: 70000,
        budgetPeriod: BudgetPeriod.monthly,
      );
      const none = ConceptModel(id: 'c', subcategoryId: 's', name: 'x');
      expect(monthly.weeklyBudgetCentsFor(lastWeek), isNull);
      expect(none.weeklyBudgetCentsFor(lastWeek), isNull);
    });
  });

  group('matriz y dashboard usan el presupuesto proporcional', () {
    final today = DateTime(2026, 12, 14);
    late ProviderContainer container;
    late ConceptModel concept;

    setUp(() async {
      final seed = MockSeedService.createSeedData(referenceToday: today);
      // Concepto de gasto del seed con presupuesto semanal; se fija en
      // CA$700 para que los números sean redondos.
      final original = seed.concepts.firstWhere(
        (c) => c.budgetPeriod == BudgetPeriod.weekly,
      );
      concept = original.copyWith(budgetCents: 70000);
      final account = seed.accounts.first.id;
      TransactionModel expense(String id, DateTime date, int cents) =>
          TransactionModel(
            id: id,
            type: TransactionType.expense,
            date: date,
            amountCents: cents,
            description: 'Gasto',
            status: TransactionStatus.projected,
            accountId: account,
            conceptId: concept.id,
          );
      final data = CashFlowSnapshot(
        settings: seed.settings,
        accounts: seed.accounts,
        macroCategories: seed.macroCategories,
        categories: seed.categories,
        subcategories: seed.subcategories,
        concepts: <ConceptModel>[
          for (final c in seed.concepts) c.id == concept.id ? concept : c,
        ],
        transactions: <TransactionModel>[
          // 28-31 Dic (4 días, límite CA$400): CA$500 -> excede.
          expense('t_last', DateTime(2026, 12, 29), 50000),
          // 07-13 Dic (7 días, límite CA$700): CA$500 -> 71 %, sin alerta.
          expense('t_full', DateTime(2026, 12, 9), 50000),
        ],
        recurringRules: const [],
        recurrenceExceptions: const [],
      );
      container = ProviderContainer(
        overrides: <Override>[
          todayProvider.overrideWithValue(today),
          cashFlowRepositoryProvider.overrideWithValue(
            InMemoryCashFlowRepository(initialData: data),
          ),
        ],
      );
      await container.read(cashFlowDataProvider.future);
    });

    tearDown(() => container.dispose());

    test('la matriz marca la semana recortada y no la completa', () {
      final vm = container.read(matrixViewModelProvider).requireValue;
      expect(vm.isConceptOverWeeklyBudget(concept, lastWeek.key), isTrue);
      expect(vm.isConceptOverWeeklyBudget(concept, fullWeek.key), isFalse);
    });

    test('el dashboard alerta con el límite proporcional', () {
      final vm = container.read(dashboardViewModelProvider).requireValue;
      final alerts = vm.budgetAlerts
          .where((a) => a.concept.id == concept.id)
          .toList();
      expect(alerts, hasLength(1));
      expect(alerts.single.week, lastWeek);
      expect(alerts.single.budgetCents, 40000);
      expect(alerts.single.spentCents, 50000);
      expect(alerts.single.isExceeded, isTrue);
    });
  });
}
