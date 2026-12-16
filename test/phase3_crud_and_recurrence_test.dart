import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/macro_category_model.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  group('Fase 3 - Jerarquía CRUD (Macro-categoría -> Categoría -> Subcategoría -> Concepto)', () {
    testWidgets(
      'crea Macro-categoría, Categoría, Subcategoría y Concepto con presupuesto, y archiva preservando historial',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        final repo = InMemoryCashFlowRepository(
          initialData: MockSeedService.createSeedData(
            referenceToday: fixedToday,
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

        // Abrir pantalla de Macro-categorías y conceptos
        await tester.tap(
          find.byKey(const ValueKey<String>('open_categories_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Macro-categorías y conceptos'), findsOneWidget);
        expect(find.text('Gastos Fijos'), findsOneWidget);
        expect(find.text('Gastos Variables'), findsOneWidget);

        // 1. Crear Macro-categoría "Ahorro e Inversión" (Gasto)
        await tester.tap(find.byKey(const ValueKey<String>('add_macro_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('macro_dialog_name')),
          'Ahorro e Inversión',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('macro_dialog_confirm')),
        );
        await tester.pumpAndSettle();

        final snapAfterMacro = await repo.loadSnapshot();
        final createdMacro = snapAfterMacro.macroCategories.firstWhere(
          (m) => m.name == 'Ahorro e Inversión',
        );
        expect(createdMacro.type, MacroCategoryType.expense);

        // 2. Crear Categoría "Inversiones" dentro de "Ahorro e Inversión"
        final listScrollable = find.byType(Scrollable).first;
        final addCatBtn = find.byKey(
          ValueKey<String>('add_cat_${createdMacro.id}'),
        );
        await tester.scrollUntilVisible(
          addCatBtn,
          300,
          scrollable: listScrollable,
        );
        await tester.tap(addCatBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('cat_dialog_name')),
          'Inversiones',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cat_dialog_confirm')),
        );
        await tester.pumpAndSettle();

        final snapAfterCat = await repo.loadSnapshot();
        final createdCat = snapAfterCat.categories.firstWhere(
          (c) => c.name == 'Inversiones',
        );
        expect(createdCat.macroCategoryId, createdMacro.id);

        // 3. Crear Subcategoría "Fondos" dentro de "Inversiones"
        final addSubBtn = find.byKey(
          ValueKey<String>('add_sub_${createdCat.id}'),
        );
        await tester.scrollUntilVisible(
          addSubBtn,
          300,
          scrollable: listScrollable,
        );
        await tester.tap(addSubBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('sub_dialog_name')),
          'Fondos',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_dialog_confirm')),
        );
        await tester.pumpAndSettle();

        final snapAfterSub = await repo.loadSnapshot();
        final createdSub = snapAfterSub.subcategories.firstWhere(
          (s) => s.name == 'Fondos',
        );
        expect(createdSub.categoryId, createdCat.id);

        // 4. Crear Concepto "CDT Mensual" con presupuesto mensual de CA$300
        final addConceptBtn = find.byKey(
          ValueKey<String>('add_concept_${createdSub.id}'),
        );
        await tester.scrollUntilVisible(
          addConceptBtn,
          300,
          scrollable: listScrollable,
        );
        await tester.tap(addConceptBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('concept_dialog_name')),
          'CDT Mensual',
        );
        await tester.tap(find.text('Definir presupuesto'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('concept_dialog_budget')),
          '300',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('concept_dialog_confirm')),
        );
        await tester.pumpAndSettle();

        final snapAfterConcept = await repo.loadSnapshot();
        final createdConcept = snapAfterConcept.concepts.firstWhere(
          (c) => c.name == 'CDT Mensual',
        );
        expect(createdConcept.subcategoryId, createdSub.id);
        expect(createdConcept.budgetCents, Money.fromDollars(300));
        expect(createdConcept.budgetPeriod, BudgetPeriod.monthly);

        // 4. Archivar un concepto con movimientos ("Alquiler") preserva historial
        final deleteRentBtn = find.byKey(
          const ValueKey<String>(
            'delete_concept_${MockSeedService.conceptRentId}',
          ),
        );
        await tester.scrollUntilVisible(
          deleteRentBtn,
          -300,
          scrollable: listScrollable,
        );
        await tester.ensureVisible(deleteRentBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteRentBtn);
        await tester.pumpAndSettle();
        expect(find.text('Archivar'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('confirm_hierarchy_delete')),
        );
        await tester.pumpAndSettle();

        final snapAfterArchive = await repo.loadSnapshot();
        expect(
          snapAfterArchive.concepts
              .firstWhere((c) => c.id == MockSeedService.conceptRentId)
              .isArchived,
          isTrue,
        );
      },
    );
  });

  group('Fase 3 - Edición, eliminación y recurrencias en CellDetailModal', () {
    testWidgets(
      'marca como Realizado, edita "Solo esta", edita "Esta y las siguientes" y elimina ocurrencia sin duplicar',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        final repo = InMemoryCashFlowRepository(
          initialData: MockSeedService.createSeedData(
            referenceToday: fixedToday,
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

        // Abrir celda Supermercado semana 14-20 Dic (ocurrencia 2026-12-19, $ 260.000 proyectado)
        final cellDec14 = find.byKey(
          const ValueKey<String>(
            'cell_${MockSeedService.conceptGroceriesId}_2026-12-14',
          ),
        );
        await tester.ensureVisible(cellDec14);
        await tester.tap(cellDec14);
        await tester.pumpAndSettle();

        const txIdDec19 = 'rec_rule_groceries_2026-12-19';
        expect(find.text('Proyectado'), findsOneWidget);

        // 1. Marcar como Realizado (crea excepción modified sin duplicar)
        await tester.tap(find.byKey(const ValueKey<String>('tx_toggle_$txIdDec19')));
        await tester.pumpAndSettle();
        expect(find.text('Realizado'), findsOneWidget);

        var snap = await repo.loadSnapshot();
        expect(
          snap.recurrenceExceptions.any(
            (e) =>
                e.ruleId == 'rule_groceries' &&
                e.originalDate == DateTime(2026, 12, 19) &&
                e.overrideStatus == TransactionStatus.actual,
          ),
          isTrue,
        );

        // 2. Editar "Solo esta" -> cambiar monto a CA$310
        await tester.tap(find.byKey(const ValueKey<String>('tx_edit_$txIdDec19')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('edit_scope_single')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('tx_form_amount')),
          '310',
        );
        await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
        await tester.pumpAndSettle();

        expect(find.text(Money.format(Money.fromDollars(310))), findsWidgets);

        // Cerrar modal de 14-20 Dic
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pumpAndSettle();

        // 3. Abrir semana siguiente (21-27 Dic, ocurrencia 2026-12-26) -> sigue en CA$210
        final cellDec21 = find.byKey(
          const ValueKey<String>(
            'cell_${MockSeedService.conceptGroceriesId}_2026-12-21',
          ),
        );
        await tester.tap(cellDec21);
        await tester.pumpAndSettle();
        expect(find.text(Money.format(Money.fromDollars(210))), findsWidgets);

        // Editar "Esta y las siguientes" -> cambiar monto a CA$290
        const txIdDec26 = 'rec_rule_groceries_2026-12-26';
        await tester.tap(find.byKey(const ValueKey<String>('tx_edit_$txIdDec26')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('edit_scope_following')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('tx_form_amount')),
          '290',
        );
        await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
        await tester.pumpAndSettle();

        // Verifica que la serie se dividió: la regla vieja termina el 2026-12-25
        // y la nueva regla aplica CA$290 desde el 2026-12-26 en adelante.
        snap = await repo.loadSnapshot();
        final oldRule = snap.recurringRules.firstWhere(
          (r) => r.id == 'rule_groceries',
        );
        expect(oldRule.endDate, DateTime(2026, 12, 25));

        final splitRule = snap.recurringRules.firstWhere(
          (r) =>
              r.id != 'rule_groceries' &&
              r.conceptId == MockSeedService.conceptGroceriesId,
        );
        expect(splitRule.amountCents, Money.fromDollars(290));
        expect(splitRule.startDate, DateTime(2026, 12, 26));

        // 4. Eliminar "Solo esta" en la nueva serie -> la celda queda vacía
        final newTxIdDec26 = 'rec_${splitRule.id}_2026-12-26';
        await tester.tap(
          find.byKey(ValueKey<String>('tx_delete_$newTxIdDec26')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('delete_scope_single')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sin movimientos en esta semana'), findsOneWidget);

        snap = await repo.loadSnapshot();
        expect(
          snap.recurrenceExceptions.any(
            (e) =>
                e.ruleId == splitRule.id &&
                e.originalDate == DateTime(2026, 12, 26) &&
                e.exceptionType == RecurrenceExceptionType.deleted,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'convierte un ingreso único existente en recurrente Quincenal fijo (1 y 15) sin duplicar',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 14);
        final seed = MockSeedService.createSeedData(referenceToday: fixedToday);
        final standaloneIncome = TransactionModel(
          id: 'tx_single_salary',
          type: TransactionType.income,
          date: DateTime(2026, 12, 15),
          amountCents: Money.fromDollars(1800),
          description: 'Pago nómina secundaria',
          status: TransactionStatus.projected,
          accountId: MockSeedService.accBankId,
          conceptId: MockSeedService.conceptFreelanceId,
        );
        final repo = InMemoryCashFlowRepository(
          initialData: seed.copyWith(
            transactions: <TransactionModel>[
              ...seed.transactions,
              standaloneIncome,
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

        // Abrir celda Ingresos extra en semana 14-20 Dic
        final cell = find.byKey(
          const ValueKey<String>(
            'cell_${MockSeedService.conceptFreelanceId}_2026-12-14',
          ),
        );
        await tester.ensureVisible(cell);
        await tester.tap(cell);
        await tester.pumpAndSettle();

        expect(find.text('Pago nómina secundaria'), findsOneWidget);

        // Editar el movimiento único y cambiar su frecuencia a Quincenal fijo (2 veces al mes)
        await tester.tap(
          find.byKey(const ValueKey<String>('tx_edit_tx_single_salary')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('tx_form_frequency')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(RecurrenceFrequency.semiMonthly.labelEs).last,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Días 1 y 15'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
        await tester.pumpAndSettle();

        // El movimiento único se eliminó y pasó a ser una regla semiMonthly (1 y 15) sin duplicar
        final saved = await repo.loadSnapshot();
        expect(
          saved.transactions.any((t) => t.id == 'tx_single_salary'),
          isFalse,
        );
        final createdRule = saved.recurringRules.firstWhere(
          (r) => r.description == 'Pago nómina secundaria',
        );
        expect(createdRule.frequency, RecurrenceFrequency.semiMonthly);
        expect(createdRule.dayOfMonth, 1);
        expect(createdRule.secondDayOfMonth, 15);
      },
    );
  });
}
