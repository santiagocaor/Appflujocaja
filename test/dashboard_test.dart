import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/account_model.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/providers/dashboard_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/balance_calculator.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  group('BalanceCalculator.calculateAccountBalancesAsOf', () {
    test(
      'aplica ingresos, gastos y transferencias por cuenta manteniendo la suma global exacta',
      () {
        final accounts = <AccountModel>[
          AccountModel(
            id: 'bank',
            name: 'Banco',
            type: AccountType.bank,
            initialBalanceCents: Money.fromPesos(2000000),
          ),
          AccountModel(
            id: 'card',
            name: 'Tarjeta',
            type: AccountType.creditCard,
            initialBalanceCents: Money.fromPesos(-500000),
          ),
        ];

        final txs = <TransactionModel>[
          TransactionModel(
            id: 't_inc',
            type: TransactionType.income,
            date: DateTime(2026, 12, 8),
            amountCents: Money.fromPesos(1000000),
            description: 'Salario',
            status: TransactionStatus.actual,
            accountId: 'bank',
            conceptId: 'c1',
          ),
          TransactionModel(
            id: 't_exp',
            type: TransactionType.expense,
            date: DateTime(2026, 12, 9),
            amountCents: Money.fromPesos(200000),
            description: 'Compra TC',
            status: TransactionStatus.actual,
            accountId: 'card',
            conceptId: 'c2',
          ),
          TransactionModel(
            id: 't_tr',
            type: TransactionType.transfer,
            date: DateTime(2026, 12, 10),
            amountCents: Money.fromPesos(600000),
            description: 'Abono TC',
            status: TransactionStatus.actual,
            accountId: 'bank',
            destinationAccountId: 'card',
          ),
          // Proyectado futuro: ignorado cuando onlyActual = true
          TransactionModel(
            id: 't_proj',
            type: TransactionType.expense,
            date: DateTime(2026, 12, 12),
            amountCents: Money.fromPesos(300000),
            description: 'Proyectado',
            status: TransactionStatus.projected,
            accountId: 'bank',
            conceptId: 'c2',
          ),
        ];

        final perAccount = BalanceCalculator.calculateAccountBalancesAsOf(
          accounts: accounts,
          startDate: DateTime(2026, 12, 7),
          transactions: txs,
          asOfDate: DateTime(2026, 12, 14),
          onlyActual: true,
        );

        // Banco: 2.000.000 + 1.000.000 - 600.000 = 2.400.000
        // Tarjeta: -500.000 - 200.000 + 600.000 = -100.000
        expect(perAccount['bank'], Money.fromPesos(2400000));
        expect(perAccount['card'], Money.fromPesos(-100000));

        final globalReal = BalanceCalculator.calculateRealBalanceAsOf(
          accounts: accounts,
          startDate: DateTime(2026, 12, 7),
          transactions: txs,
          asOfDate: DateTime(2026, 12, 14),
        );
        expect(perAccount['bank']! + perAccount['card']!, globalReal);
      },
    );
  });

  group('DashboardViewModel y DashboardScreen (Fase 4)', () {
    testWidgets(
      'renderiza gráficos fl_chart, alertas de presupuesto/saldo bajo y confirma proyectado vencido en vivo',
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

        // Agregamos:
        // 1) Un movimiento proyectado vencido (3 días atrás: 11 Dic 2026, $ 180.000)
        // 2) Un gasto extra en Supermercado (semana 14-20 Dic, $ 80.000) para superar
        //    el presupuesto semanal de $ 280.000 ($ 260k + $ 80k = $ 340k -> Excedido).
        final overdueTx = TransactionModel(
          id: 'tx_overdue_1',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 11),
          amountCents: Money.fromPesos(180000),
          description: 'Factura agua pendiente',
          status: TransactionStatus.projected,
          accountId: MockSeedService.accBankId,
          conceptId: MockSeedService.conceptElectricityId,
        );
        final overBudgetTx = TransactionModel(
          id: 'tx_over_budget_groceries',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 15),
          amountCents: Money.fromPesos(80000),
          description: 'Compra adicional supermercado',
          status: TransactionStatus.projected,
          accountId: MockSeedService.accCardId,
          conceptId: MockSeedService.conceptGroceriesId,
        );

        final repo = InMemoryCashFlowRepository(
          initialData: baseSeed.copyWith(
            transactions: <TransactionModel>[
              ...baseSeed.transactions,
              overdueTx,
              overBudgetTx,
            ],
          ),
        );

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

        // Abrir Dashboard desde el AppBar de la matriz
        await tester.tap(
          find.byKey(const ValueKey<String>('open_dashboard_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dashboard'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('kpi_real_today')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('kpi_projected_eom')),
          findsOneWidget,
        );

        // Verificar alertas visibles: proyectado vencido, saldo bajo y presupuesto excedido
        expect(
          find.byKey(const ValueKey<String>('overdue_projected_card')),
          findsOneWidget,
        );
        expect(find.text('Factura agua pendiente'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('low_balance_alerts_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('budget_alerts_card')),
          findsOneWidget,
        );
        expect(find.textContaining('Excedido'), findsWidgets);

        // Verificar que los 3 gráficos fl_chart se renderizan
        expect(find.byType(LineChart), findsOneWidget);
        expect(find.byType(BarChart), findsOneWidget);
        expect(find.byType(PieChart), findsOneWidget);

        // Verificar tarjeta de saldos por cuenta
        expect(
          find.byKey(const ValueKey<String>('accounts_summary_card')),
          findsOneWidget,
        );

        // Confirmar el movimiento proyectado vencido directamente desde el Dashboard
        final confirmBtn = find.byKey(
          const ValueKey<String>('confirm_overdue_tx_overdue_1'),
        );
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        // Ya no hay proyectados vencidos y el registro se actualizó sin duplicarse
        expect(
          find.byKey(const ValueKey<String>('overdue_projected_card')),
          findsNothing,
        );
        final saved = await repo.loadSnapshot();
        final matching = saved.transactions
            .where((t) => t.id == 'tx_overdue_1')
            .toList();
        expect(matching.length, 1);
        expect(matching.first.status, TransactionStatus.actual);
      },
    );

    test(
      'dashboardViewModelProvider calcula correctamente distribución por Macro-categoría y presupuestos',
      () async {
        final fixedToday = DateTime(2026, 12, 14);
        final seed = MockSeedService.createSeedData(referenceToday: fixedToday);

        // Agregamos un gasto extra en Electricidad (presupuesto mensual $ 220.000;
        // regla mensual $ 195.000 + $ 50.000 = $ 245.000 -> excedido mensual)
        final extraElectricity = TransactionModel(
          id: 'tx_elec_extra',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 16),
          amountCents: Money.fromPesos(50000),
          description: 'Recargo energía',
          status: TransactionStatus.projected,
          accountId: MockSeedService.accBankId,
          conceptId: MockSeedService.conceptElectricityId,
        );

        final container = ProviderContainer(
          overrides: <Override>[
            todayProvider.overrideWithValue(fixedToday),
            cashFlowRepositoryProvider.overrideWithValue(
              InMemoryCashFlowRepository(
                initialData: seed.copyWith(
                  transactions: <TransactionModel>[
                    ...seed.transactions,
                    extraElectricity,
                  ],
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(cashFlowDataProvider.future);
        final vm = container.read(dashboardViewModelProvider).requireValue;

        // Distribución por Macro-categoría suma ~100%
        expect(vm.expenseSlicesByMacro, isNotEmpty);
        final totalPct = vm.expenseSlicesByMacro.fold<double>(
          0,
          (sum, s) => sum + s.percentage,
        );
        expect(totalPct, closeTo(100.0, 0.01));

        // Alerta de presupuesto mensual excedido detectada en Electricidad
        final elecAlert = vm.budgetAlerts.firstWhere(
          (a) =>
              a.concept.id == MockSeedService.conceptElectricityId &&
              a.period == BudgetPeriod.monthly,
        );
        expect(elecAlert.isExceeded, isTrue);
        expect(elecAlert.spentCents, Money.fromPesos(245000));
        expect(elecAlert.budgetCents, Money.fromPesos(220000));

        // Alerta de saldo bajo detectada en horizonte
        expect(vm.lowBalanceAlerts, isNotEmpty);
      },
    );
  });
}
