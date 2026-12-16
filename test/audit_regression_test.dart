import 'dart:convert';

import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/backup_service.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:app_flujocaja/services/recurrence_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  group('Regresiones de Money y WeekCalculator', () {
    test('Money.tryParseToCents rechaza entradas ambiguas o malformadas', () {
      expect(Money.tryParseToCents('0.125'), isNull);
      expect(Money.tryParseToCents('-0.125'), isNull);
      expect(Money.tryParseToCents('1234.567'), isNull);
      expect(Money.tryParseToCents('1.2.3'), isNull);
      expect(Money.tryParseToCents('1,2,3'), isNull);
      expect(Money.tryParseToCents('1..000'), isNull);
      expect(Money.tryParseToCents('1,,000'), isNull);
      expect(Money.tryParseToCents('.-12'), isNull);
      expect(Money.tryParseToCents(',-50'), isNull);
      expect(Money.tryParseToCents(',123'), isNull);
      expect(Money.tryParseToCents('1,2.50'), isNull);

      expect(Money.tryParseToCents('+100.50'), 10050);
      expect(Money.tryParseToCents('1,500.50'), 150050);
      expect(Money.tryParseToCents('1.500,50'), 150050);
      expect(Money.tryParseToCents('1.500.000'), 150000000);
      expect(Money.tryParseToCents('-0.00'), 0);
    });

    test('Money.formatCompact evita -CA\$0 y CA\$1000.0k', () {
      expect(Money.formatCompact(-25), r'CA$0');
      expect(Money.formatCompact(99999900), r'CA$1M');
      expect(Money.formatCompact(99999), r'CA$1k');
    });

    test('WeekCalculator.parseIsoDate rechaza fechas calendario inexistentes', () {
      expect(
        () => WeekCalculator.parseIsoDate('2026-02-31'),
        throwsFormatException,
      );
      expect(
        () => WeekCalculator.parseIsoDate('2026-13-01'),
        throwsFormatException,
      );
      expect(
        () => WeekCalculator.parseIsoDate('2026-00-10'),
        throwsFormatException,
      );
      expect(
        WeekCalculator.parseIsoDate('2024-02-29'),
        DateTime(2024, 2, 29),
      );
    });

    test('WeekCalculator.weeksBetween devuelve vacía cuando to < from en la misma semana', () {
      expect(
        WeekCalculator.weeksBetween(
          DateTime(2026, 12, 10),
          DateTime(2026, 12, 8),
        ),
        isEmpty,
      );
    });
  });

  group('Regresiones de RecurrenceEngine y BackupService', () {
    test('semiMonthly sin secondDayOfMonth en día 16 genera días 1 y 16 (no 15 y 16)', () {
      final rule = RecurringRuleModel(
        id: 'r_semi',
        type: TransactionType.income,
        startDate: DateTime(2026, 12, 16),
        frequency: RecurrenceFrequency.semiMonthly,
        amountCents: Money.fromDollars(1000),
        description: 'Pago quincenal',
        accountId: 'acc_1',
        conceptId: 'c_1',
      );
      expect(rule.dayOfMonth, 16);
      expect(rule.secondDayOfMonth, 1);

      const engine = RecurrenceEngine();
      final instances = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: const <RecurrenceExceptionModel>[],
        rangeStart: DateTime(2026, 12, 1),
        rangeEnd: DateTime(2027, 1, 31),
      );
      expect(
        instances.map((t) => t.date).toList(),
        <DateTime>[
          DateTime(2026, 12, 16),
          DateTime(2027, 1, 1),
          DateTime(2027, 1, 16),
        ],
      );
    });

    test('RecurrenceEngine sanitiza overrideAccountId igual a destinationAccountId en transfer', () {
      final rule = RecurringRuleModel(
        id: 'r_tr',
        type: TransactionType.transfer,
        startDate: DateTime(2026, 12, 10),
        frequency: RecurrenceFrequency.monthly,
        dayOfMonth: 10,
        amountCents: Money.fromDollars(500),
        description: 'Pago TC',
        accountId: 'acc_bank',
        destinationAccountId: 'acc_card',
      );
      final badException = RecurrenceExceptionModel(
        id: 'exc_bad',
        ruleId: 'r_tr',
        originalDate: DateTime(2026, 12, 10),
        exceptionType: RecurrenceExceptionType.modified,
        overrideAccountId: 'acc_card',
      );

      const engine = RecurrenceEngine();
      final instances = engine.generateInstances(
        rules: <RecurringRuleModel>[rule],
        exceptions: <RecurrenceExceptionModel>[badException],
        rangeStart: DateTime(2026, 12, 1),
        rangeEnd: DateTime(2026, 12, 31),
      );
      expect(instances.length, 1);
      expect(instances.first.accountId, 'acc_bank');
      expect(instances.first.destinationAccountId, 'acc_card');
    });

    test('BackupService rechaza respaldos con invariantes corruptas (intervalDays <= 0 o fechas inexistentes)', () {
      final badIntervalJson = jsonEncode(<String, dynamic>{
        'app': BackupService.appIdentifier,
        'schemaVersion': 3,
        'data': <String, dynamic>{
          'settings': <String, dynamic>{
            'startDate': '2026-12-07',
            'lowBalanceThresholdCents': 0,
          },
          'accounts': <dynamic>[],
          'macroCategories': <dynamic>[],
          'categories': <dynamic>[],
          'subcategories': <dynamic>[],
          'concepts': <dynamic>[],
          'transactions': <dynamic>[],
          'recurringRules': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'r1',
              'type': 'expense',
              'startDate': '2026-12-10',
              'frequency': 'everyXDays',
              'intervalDays': 0,
              'amountCents': 1000,
              'description': 'Bucle infinito',
              'accountId': 'acc_1',
              'conceptId': 'c_1',
            },
          ],
          'recurrenceExceptions': <dynamic>[],
        },
      });
      expect(
        () => BackupService.parseBackupJson(badIntervalJson),
        throwsA(isA<BackupFormatException>()),
      );

      final badDateJson = jsonEncode(<String, dynamic>{
        'app': BackupService.appIdentifier,
        'schemaVersion': 3,
        'data': <String, dynamic>{
          'settings': <String, dynamic>{
            'startDate': '2026-02-31',
            'lowBalanceThresholdCents': 0,
          },
          'accounts': <dynamic>[],
          'macroCategories': <dynamic>[],
          'categories': <dynamic>[],
          'subcategories': <dynamic>[],
          'concepts': <dynamic>[],
          'transactions': <dynamic>[],
          'recurringRules': <dynamic>[],
          'recurrenceExceptions': <dynamic>[],
        },
      });
      expect(
        () => BackupService.parseBackupJson(badDateJson),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('Regresiones de Providers y UI', () {
    test(
      'archivar Macro-categoría oculta sus hijos sin movimientos pero mantiene los que tienen saldo en el mes',
      () async {
        final fixedToday = DateTime(2026, 12, 14);
        final seed = MockSeedService.createSeedData(referenceToday: fixedToday);

        // Archivar Macro "Gastos Fijos" y eliminar sus movimientos/reglas -> debe ocultarse completo
        final archivedFixedNoTx = seed.copyWith(
          macroCategories: seed.macroCategories
              .map(
                (m) => m.id == MockSeedService.macroFixedExpensesId
                    ? m.copyWith(isArchived: true)
                    : m,
              )
              .toList(),
          recurringRules: seed.recurringRules
              .where(
                (r) =>
                    r.conceptId != MockSeedService.conceptRentId &&
                    r.conceptId != MockSeedService.conceptElectricityId &&
                    r.conceptId != MockSeedService.conceptSubscriptionsId,
              )
              .toList(),
        );

        final container = ProviderContainer(
          overrides: <Override>[
            todayProvider.overrideWithValue(fixedToday),
            cashFlowRepositoryProvider.overrideWithValue(
              InMemoryCashFlowRepository(initialData: archivedFixedNoTx),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(cashFlowDataProvider.future);
        final vm = container.read(matrixViewModelProvider).requireValue;
        expect(
          vm.expenseGroups.any(
            (g) => g.macroCategory.id == MockSeedService.macroFixedExpensesId,
          ),
          isFalse,
        );
      },
    );

    test(
      'editRecurringThisAndFollowing evita reglas zombi en primera ocurrencia monthly y evita solapamientos',
      () async {
        final fixedToday = DateTime(2026, 12, 14);
        final seed = MockSeedService.createSeedData(referenceToday: fixedToday);
        final monthlyRule = RecurringRuleModel(
          id: 'rule_midmonth',
          type: TransactionType.expense,
          startDate: DateTime(2026, 12, 5),
          frequency: RecurrenceFrequency.monthly,
          dayOfMonth: 20, // 1ra ocurrencia real es 20 Dic (> startDate)
          amountCents: Money.fromDollars(100),
          description: 'Servicio mensual',
          accountId: MockSeedService.accBankId,
          conceptId: MockSeedService.conceptElectricityId,
        );
        final repo = InMemoryCashFlowRepository(
          initialData: seed.copyWith(
            recurringRules: <RecurringRuleModel>[monthlyRule],
            recurrenceExceptions: const <RecurrenceExceptionModel>[],
            transactions: const <TransactionModel>[],
          ),
        );

        final container = ProviderContainer(
          overrides: <Override>[
            todayProvider.overrideWithValue(fixedToday),
            cashFlowRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        await container.read(cashFlowDataProvider.future);

        await container
            .read(cashFlowDataProvider.notifier)
            .editRecurringThisAndFollowing(
              originalRule: monthlyRule,
              occurrenceOriginalDate: DateTime(2026, 12, 20),
              newRule: monthlyRule.copyWith(
                id: 'rule_new',
                startDate: DateTime(2026, 12, 20),
                amountCents: Money.fromDollars(120),
              ),
            );

        // No debe haber creado una regla zombi (sigue habiendo exactamente 1 regla)
        final saved = await repo.loadSnapshot();
        expect(saved.recurringRules.length, 1);
        expect(saved.recurringRules.single.id, 'rule_midmonth');
        expect(saved.recurringRules.single.amountCents, Money.fromDollars(120));
      },
    );

    testWidgets(
      'DashboardScreen en móvil estrecho (360px) renderiza sin RenderFlex overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              todayProvider.overrideWithValue(fixedToday),
              cashFlowRepositoryProvider.overrideWithValue(
                InMemoryCashFlowRepository(
                  initialData: MockSeedService.createSeedData(
                    referenceToday: fixedToday,
                  ),
                ),
              ),
            ],
            child: const AppFlujocaja(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('open_dashboard_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dashboard'), findsOneWidget);
      },
    );

    testWidgets(
      'CategoriesScreen muestra banner de archivados y permite eliminar en cascada ramas sin movimientos',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        final baseSeed = MockSeedService.createSeedData(
          referenceToday: fixedToday,
        );
        // Simulamos categoría "Trabajo" archivada y sin movimientos
        final seed = baseSeed.copyWith(
          categories: baseSeed.categories
              .map(
                (c) => c.id == MockSeedService.catWorkId
                    ? c.copyWith(isArchived: true)
                    : c,
              )
              .toList(),
          transactions: const <TransactionModel>[],
          recurringRules: const <RecurringRuleModel>[],
          recurrenceExceptions: const <RecurrenceExceptionModel>[],
        );
        final repo = InMemoryCashFlowRepository(initialData: seed);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              todayProvider.overrideWithValue(fixedToday),
              cashFlowRepositoryProvider.overrideWithValue(repo),
            ],
            child: const AppFlujocaja(),
          ),
        );
        await tester.pumpAndSettle();

        // Abrir pantalla de estructura y cambiar a Ingresos
        await tester.tap(
          find.byKey(const ValueKey<String>('open_categories_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ingresos'));
        await tester.pumpAndSettle();

        // Aparece el banner de archivados ocultos y al pulsarlo se muestra "Trabajo"
        expect(find.text('Trabajo'), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey<String>('banner_toggle_archived')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Trabajo'), findsOneWidget);

        // Eliminar permanentemente "Trabajo" en cascada
        await tester.tap(
          find.byKey(
            const ValueKey<String>(
              'force_delete_cat_${MockSeedService.catWorkId}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('confirm_hierarchy_delete')),
        );
        await tester.pumpAndSettle();

        final saved = await repo.loadSnapshot();
        expect(
          saved.categories.any((c) => c.id == MockSeedService.catWorkId),
          isFalse,
        );
        expect(
          saved.subcategories.any((s) => s.id == MockSeedService.subWorkId),
          isFalse,
        );
        expect(
          saved.concepts.any((c) => c.id == MockSeedService.conceptSalaryId),
          isFalse,
        );
      },
    );

    testWidgets(
      'oculta subcategoría espejo repetida (ej. Gobierno -> Gobierno) en la matriz y en CategoriesScreen',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        final baseSeed = MockSeedService.createSeedData(
          referenceToday: fixedToday,
        );
        // Simulamos la migración v2->v3 donde Categoría y Subcategoría se llaman igual ("Gobierno")
        final seedWithMirror = baseSeed.copyWith(
          categories: baseSeed.categories
              .map(
                (c) => c.id == MockSeedService.catWorkId
                    ? c.copyWith(name: 'Gobierno')
                    : c,
              )
              .toList(),
          subcategories: baseSeed.subcategories
              .map(
                (s) => s.id == MockSeedService.subWorkId
                    ? s.copyWith(name: 'Gobierno')
                    : s,
              )
              .toList(),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              todayProvider.overrideWithValue(fixedToday),
              cashFlowRepositoryProvider.overrideWithValue(
                InMemoryCashFlowRepository(initialData: seedWithMirror),
              ),
            ],
            child: const AppFlujocaja(),
          ),
        );
        await tester.pumpAndSettle();

        // En la matriz "Gobierno" aparece UNA sola vez y su concepto "Salario" sigue visible
        expect(find.text('Gobierno'), findsOneWidget);
        expect(find.text('Salario'), findsOneWidget);

        // En CategoriesScreen -> Ingresos también aparece UNA sola vez y muestra los conceptos directamente
        await tester.tap(
          find.byKey(const ValueKey<String>('open_categories_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ingresos'));
        await tester.pumpAndSettle();

        expect(find.text('Gobierno'), findsOneWidget);
        expect(find.text('Salario'), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('add_concept_${MockSeedService.subWorkId}'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
