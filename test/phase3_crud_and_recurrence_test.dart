import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/macro_category_model.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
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

  group('Fase 3 - Jerarquía CRUD (Macro-categoría -> Subcategoría -> Concepto)', () {
    testWidgets(
      'crea Macro-categoría, Subcategoría y Concepto con presupuesto, y los refleja en la matriz',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 960);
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

        // 2. Crear Subcategoría "Fondos" dentro de "Ahorro e Inversión"
        final listScrollable = find.byType(Scrollable).first;
        final addSubBtn = find.byKey(
          ValueKey<String>('add_sub_${createdMacro.id}'),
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
        expect(createdSub.macroCategoryId, createdMacro.id);

        // 3. Crear Concepto "CDT Mensual" con presupuesto mensual de $ 300.000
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
          '300000',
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
        expect(createdConcept.budgetCents, Money.fromPesos(300000));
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
        tester.view.physicalSize = const Size(1280, 960);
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

        // 2. Editar "Solo esta" -> cambiar monto a $ 310.000
        await tester.tap(find.byKey(const ValueKey<String>('tx_edit_$txIdDec19')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('edit_scope_single')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('tx_form_amount')),
          '310000',
        );
        await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
        await tester.pumpAndSettle();

        expect(find.text(Money.format(Money.fromPesos(310000))), findsWidgets);

        // Cerrar modal de 14-20 Dic
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pumpAndSettle();

        // 3. Abrir semana siguiente (21-27 Dic, ocurrencia 2026-12-26) -> sigue en $ 260.000
        final cellDec21 = find.byKey(
          const ValueKey<String>(
            'cell_${MockSeedService.conceptGroceriesId}_2026-12-21',
          ),
        );
        await tester.tap(cellDec21);
        await tester.pumpAndSettle();
        expect(find.text(Money.format(Money.fromPesos(260000))), findsWidgets);

        // Editar "Esta y las siguientes" -> cambiar monto a $ 290.000
        const txIdDec26 = 'rec_rule_groceries_2026-12-26';
        await tester.tap(find.byKey(const ValueKey<String>('tx_edit_$txIdDec26')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('edit_scope_following')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('tx_form_amount')),
          '290000',
        );
        await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
        await tester.pumpAndSettle();

        // Verifica que la serie se dividió: la regla vieja termina el 2026-12-25
        // y la nueva regla aplica $ 290.000 desde el 2026-12-26 en adelante.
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
        expect(splitRule.amountCents, Money.fromPesos(290000));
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
  });
}
