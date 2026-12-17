import 'dart:convert';
import 'dart:io';

import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/app_settings_model.dart';
import 'package:app_flujocaja/models/month_plan_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/providers/dashboard_providers.dart';
import 'package:app_flujocaja/repositories/cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/hive_cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/backup_service.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:app_flujocaja/services/month_plan_service.dart';
import 'package:app_flujocaja/services/recurrence_engine.dart';
import 'package:app_flujocaja/ui/screens/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Plan mensual (foto del flujo de caja) y comparación plan vs real.
void main() {
  // Lunes 14 Dic 2026: ya empezaron 01-06, 07-13 y 14-20 Dic.
  final today = DateTime(2026, 12, 14);
  const groceries = MockSeedService.conceptGroceriesId;
  const rent = MockSeedService.conceptRentId;
  const salary = MockSeedService.conceptSalaryId;
  const bank = MockSeedService.accBankId;
  const week1 = '2026-12-01';
  const week2 = '2026-12-07';
  const week4 = '2026-12-21';

  TransactionModel tx(
    String id,
    TransactionType type,
    DateTime date,
    int cents, {
    String? conceptId,
    TransactionStatus status = TransactionStatus.projected,
  }) => TransactionModel(
    id: id,
    type: type,
    date: date,
    amountCents: cents,
    description: id,
    status: status,
    accountId: bank,
    destinationAccountId: type == TransactionType.transfer
        ? MockSeedService.accCashId
        : null,
    conceptId: conceptId,
  );

  CashFlowSnapshot buildData({DateTime? startDate}) {
    final seed = MockSeedService.createSeedData(referenceToday: today);
    return CashFlowSnapshot(
      settings: AppSettingsModel(startDate: startDate ?? DateTime(2026, 12, 1)),
      accounts: seed.accounts,
      macroCategories: seed.macroCategories,
      categories: seed.categories,
      concepts: seed.concepts,
      transactions: <TransactionModel>[
        tx(
          'salary',
          TransactionType.income,
          DateTime(2026, 12, 4),
          300000,
          conceptId: salary,
          status: TransactionStatus.actual,
        ),
        tx(
          'g1',
          TransactionType.expense,
          DateTime(2026, 12, 9),
          20000,
          conceptId: groceries,
        ),
        tx(
          'g2',
          TransactionType.expense,
          DateTime(2026, 12, 22),
          15000,
          conceptId: groceries,
        ),
        // Las transferencias no forman parte del plan.
        tx('move', TransactionType.transfer, DateTime(2026, 12, 5), 5000),
      ],
      recurringRules: <RecurringRuleModel>[
        RecurringRuleModel(
          id: 'rule_rent',
          type: TransactionType.expense,
          startDate: DateTime(2026, 11, 1),
          frequency: RecurrenceFrequency.monthly,
          dayOfMonth: 1,
          amountCents: 185000,
          description: 'Arriendo',
          accountId: bank,
          conceptId: rent,
        ),
      ],
      recurrenceExceptions: const [],
    );
  }

  group('MonthPlanService.capture', () {
    test(
      'suma proyectados, realizados y recurrencias por concepto y tramo',
      () {
        final plan = MonthPlanService.capture(
          snapshot: buildData(),
          engine: const RecurrenceEngine(),
          year: 2026,
          month: 12,
          capturedOn: today,
        );
        expect(plan.id, 'plan_2026-12');
        expect(plan.conceptWeekCents, <String, Map<String, int>>{
          salary: <String, int>{week1: 300000},
          groceries: <String, int>{week2: 20000, week4: 15000},
          rent: <String, int>{week1: 185000},
        });
      },
    );

    test('ignora lo anterior a la fecha de inicio', () {
      final plan = MonthPlanService.capture(
        snapshot: buildData(startDate: DateTime(2026, 12, 7)),
        engine: const RecurrenceEngine(),
        year: 2026,
        month: 12,
        capturedOn: today,
      );
      expect(plan.conceptWeekCents.keys, <String>[groceries]);
    });

    test('no fija automáticamente meses anteriores al inicio', () {
      final data = buildData(startDate: DateTime(2027, 1, 4));
      expect(MonthPlanService.needsAutoCapture(data, today), isFalse);
      expect(MonthPlanService.needsAutoCapture(buildData(), today), isTrue);
    });
  });

  group('plan vs real en providers', () {
    late InMemoryCashFlowRepository repo;
    late ProviderContainer container;

    ProviderContainer open(DateTime day) => ProviderContainer(
      overrides: <Override>[
        todayProvider.overrideWithValue(day),
        cashFlowRepositoryProvider.overrideWithValue(repo),
      ],
    );

    setUp(() async {
      repo = InMemoryCashFlowRepository(initialData: buildData());
      container = open(today);
      await container.read(cashFlowDataProvider.future);
    });

    tearDown(() => container.dispose());

    Future<void> confirmGroceriesAt(int cents) async {
      final snapshot = container.read(cashFlowDataProvider).requireValue;
      final g1 = snapshot.transactions.firstWhere((t) => t.id == 'g1');
      await container
          .read(cashFlowDataProvider.notifier)
          .updateTransaction(
            g1.copyWith(amountCents: cents, status: TransactionStatus.actual),
          );
    }

    test('la primera apertura del mes fija el plan y no lo repite', () async {
      final plans = await repo.getMonthPlans();
      expect(plans, hasLength(1));
      expect(plans.single.id, 'plan_2026-12');
      expect(plans.single.capturedOn, today);

      // Cambios posteriores no tocan el plan, ni al volver a abrir la app.
      await confirmGroceriesAt(26000);
      container.dispose();
      container = open(DateTime(2026, 12, 20));
      await container.read(cashFlowDataProvider.future);
      final again = await repo.getMonthPlans();
      expect(again, hasLength(1));
      expect(again.single.capturedOn, today);
      expect(again.single.centsFor(groceries, week2), 20000);
    });

    test(
      'Real y Diferencia usan solo lo realizado y semanas iniciadas',
      () async {
        await confirmGroceriesAt(26000);
        final vm = container.read(matrixViewModelProvider).requireValue;

        expect(vm.planValues.conceptWeek[groceries]?[week2], 20000);
        expect(vm.planValues.conceptMonth[groceries], 35000);
        expect(vm.actualValues.conceptWeek[groceries]?[week2], 26000);
        expect(vm.actualValues.conceptMonth[groceries], 26000);
        // El arriendo sigue proyectado: plan sin real.
        expect(vm.actualValues.conceptMonth[rent], 0);

        final diff = vm.differenceValues;
        expect(diff.conceptWeek[groceries]?[week2], 6000);
        expect(diff.includesWeek(week4), isFalse);
        expect(diff.conceptMonth[groceries], 6000);
        expect(diff.conceptMonth[rent], -185000);
        expect(diff.conceptMonth[salary], 0);
        expect(diff.expenseMonth, 6000 - 185000);
        expect(diff.incomeMonth, 0);
      },
    );

    test('el dashboard ordena desviaciones y resume por Macro', () async {
      await confirmGroceriesAt(26000);
      await container
          .read(cashFlowDataProvider.notifier)
          .toggleTransactionStatus(
            container
                .read(matrixViewModelProvider)
                .requireValue
                .cellForConcept(rent, week1)
                .transactions
                .single,
          );
      final data = container.read(planVsActualProvider).requireValue;

      expect(data.plan?.id, 'plan_2026-12');
      expect(data.startedWeekCount, 3);
      expect(data.weekCount, 5);
      expect(data.topDeviations, hasLength(1));
      final top = data.topDeviations.single;
      expect(top.concept.id, groceries);
      expect(top.differenceCents, 6000);
      expect(top.isFavorable, isFalse);

      final variable = data.macroRows.firstWhere(
        (r) => r.macroCategory.id == MockSeedService.macroVariableExpensesId,
      );
      expect(variable.planToDateCents, 20000);
      expect(variable.actualToDateCents, 26000);
      expect(variable.planMonthCents, 35000);
      expect(variable.isFavorable, isFalse);
    });

    test('volver a fijar el plan toma los datos actuales', () async {
      await confirmGroceriesAt(26000);
      await container
          .read(cashFlowDataProvider.notifier)
          .captureMonthPlan(2026, 12);
      final vm = container.read(matrixViewModelProvider).requireValue;
      expect(vm.monthPlan?.centsFor(groceries, week2), 26000);
      expect(vm.differenceValues.conceptMonth[groceries], 0);
      expect(await repo.getMonthPlans(), hasLength(1));
    });

    test('limpiar movimientos borra los planes', () async {
      await container.read(cashFlowDataProvider.notifier).clearAllMovements();
      expect(await repo.getMonthPlans(), isEmpty);
    });
  });

  group('respaldo v4', () {
    final plan = MonthPlanModel(
      year: 2026,
      month: 12,
      capturedOn: DateTime(2026, 12, 1),
      conceptWeekCents: <String, Map<String, int>>{
        groceries: <String, int>{week2: 20000},
        // Concepto ya eliminado: el plan es una foto del pasado y se acepta.
        'concept_deleted': <String, int>{week1: 100},
      },
    );

    test('conserva los planes en el round-trip', () {
      final json = BackupService.encodeSnapshot(
        buildData().copyWith(monthPlans: <MonthPlanModel>[plan]),
      );
      final parsed = BackupService.parseBackupJson(json);
      expect(parsed.schemaVersion, BackupService.currentSchemaVersion);
      final restored = parsed.snapshot.monthPlans.single;
      expect(restored.id, plan.id);
      expect(restored.capturedOn, plan.capturedOn);
      expect(restored.conceptWeekCents, plan.conceptWeekCents);
    });

    test('acepta respaldos v3 sin planes', () {
      final root =
          jsonDecode(BackupService.encodeSnapshot(buildData()))
              as Map<String, dynamic>;
      root['schemaVersion'] = 3;
      (root['data'] as Map<String, dynamic>).remove('monthPlans');
      final parsed = BackupService.parseBackupJson(jsonEncode(root));
      expect(parsed.snapshot.monthPlans, isEmpty);
      expect(parsed.snapshot.transactions, hasLength(4));
    });

    test('rechaza dos planes del mismo mes', () {
      final json = BackupService.encodeSnapshot(
        buildData().copyWith(monthPlans: <MonthPlanModel>[plan, plan]),
      );
      expect(
        () => BackupService.parseBackupJson(json),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('Hive', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('flujocaja_plan_test_');
      Hive.init(tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('guarda planes, los reemplaza por mes y los conserva al migrar una base v3', () async {
      const prefix = 'plan_test_';
      var repo = await HiveCashFlowRepository.open(
        boxPrefix: prefix,
        seedDataBuilder: buildData,
      );
      final plan = MonthPlanService.capture(
        snapshot: await repo.loadSnapshot(),
        engine: const RecurrenceEngine(),
        year: 2026,
        month: 12,
        capturedOn: today,
      );
      await repo.saveMonthPlan(plan);
      await repo.saveMonthPlan(plan);
      await repo.close();

      // Simular una base escrita por la versión anterior (esquema v3).
      final settings = await Hive.openBox<String>('${prefix}settings');
      await settings.put('schema_version', '3');
      await settings.close();

      repo = await HiveCashFlowRepository.open(boxPrefix: prefix);
      final plans = await repo.getMonthPlans();
      expect(plans, hasLength(1));
      expect(plans.single.conceptWeekCents, plan.conceptWeekCents);
      expect((await repo.loadSnapshot()).monthPlans, hasLength(1));
      await repo.close();
      final reopened = await Hive.openBox<String>('${prefix}settings');
      expect(reopened.get('schema_version'), '5');
    });
  });

  group('pantallas', () {
    setUpAll(() async {
      await initializeDateFormatting('es_CO', null);
    });

    testWidgets(
      'la matriz muestra Plan y Diferencia y vuelve a fijar el plan',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = InMemoryCashFlowRepository(initialData: buildData());
        final container = ProviderContainer(
          overrides: <Override>[
            todayProvider.overrideWithValue(today),
            cashFlowRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        await container.read(cashFlowDataProvider.future);
        final g1 = container
            .read(cashFlowDataProvider)
            .requireValue
            .transactions
            .firstWhere((t) => t.id == 'g1');
        await container
            .read(cashFlowDataProvider.notifier)
            .updateTransaction(
              g1.copyWith(amountCents: 26000, status: TransactionStatus.actual),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const AppFlujocaja(),
          ),
        );
        await tester.pumpAndSettle();

        final groceriesCell = find.byKey(
          const ValueKey<String>('cell_${groceries}_$week2'),
        );
        expect(
          find.descendant(
            of: groceriesCell,
            matching: find.text(Money.format(26000)),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('month_plan_bar')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey<String>('value_mode_plan')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('month_plan_bar')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: groceriesCell,
            matching: find.text(Money.format(20000)),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('value_mode_difference')),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: groceriesCell,
            matching: find.text(Money.format(6000, showPlusSign: true)),
          ),
          findsOneWidget,
        );
        // La semana 21-27 Dic aún no empieza: sin diferencia.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('cell_${groceries}_$week4')),
            matching: find.text('·'),
          ),
          findsOneWidget,
        );

        // Volver a fijar el plan con confirmación.
        await tester.tap(
          find.byKey(const ValueKey<String>('capture_month_plan_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('confirm_capture_month_plan')),
        );
        await tester.pumpAndSettle();
        expect(
          container
              .read(matrixViewModelProvider)
              .requireValue
              .monthPlan
              ?.centsFor(groceries, week2),
          26000,
        );
      },
    );

    testWidgets('el dashboard muestra la desviación en móvil sin overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: <Override>[
          todayProvider.overrideWithValue(today),
          cashFlowRepositoryProvider.overrideWithValue(
            InMemoryCashFlowRepository(initialData: buildData()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(cashFlowDataProvider.future);
      final g1 = container
          .read(cashFlowDataProvider)
          .requireValue
          .transactions
          .firstWhere((t) => t.id == 'g1');
      await container
          .read(cashFlowDataProvider.notifier)
          .updateTransaction(
            g1.copyWith(amountCents: 26000, status: TransactionStatus.actual),
          );
      // Sin proyectados vencidos: esta prueba mira solo la tarjeta nueva.
      await container
          .read(cashFlowDataProvider.notifier)
          .toggleTransactionStatus(
            container
                .read(matrixViewModelProvider)
                .requireValue
                .cellForConcept(rent, week1)
                .transactions
                .single,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppFlujocaja(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'matriz');
      await tester.tap(
        find.byKey(const ValueKey<String>('open_dashboard_button')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget);

      expect(
        find.byKey(const ValueKey<String>('plan_vs_actual_card')),
        findsOneWidget,
      );
      expect(find.text('Mayores desviaciones'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('deviation_$groceries')),
        findsOneWidget,
      );
      expect(find.text(Money.format(6000, showPlusSign: true)), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
