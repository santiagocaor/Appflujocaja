import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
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

  testWidgets(
    'Configuración edita saldos iniciales, umbral de alerta, agrega cuenta y actualiza la matriz',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fixedToday = DateTime(2026, 12, 14);
      final repo = InMemoryCashFlowRepository(
        initialData: MockSeedService.createSeedData(referenceToday: fixedToday),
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

      // Abrir pantalla de Configuración desde el AppBar de la matriz
      await tester.tap(find.byKey(const ValueKey<String>('open_settings_button')));
      await tester.pumpAndSettle();

      expect(find.text('Configuración'), findsOneWidget);
      expect(find.text('Banco Principal'), findsOneWidget);
      expect(find.text('Tarjeta de Crédito'), findsOneWidget);
      expect(find.text('Efectivo'), findsOneWidget);

      // Cambiar umbral mínimo de alerta a CA$500
      final thresholdField = find.byKey(
        const ValueKey<String>('settings_threshold_field'),
      );
      await tester.enterText(thresholdField, '500');

      // Cambiar saldo inicial de Banco Principal a CA$5,000
      final bankField = find.byKey(
        const ValueKey<String>('account_balance_${MockSeedService.accBankId}'),
      );
      await tester.ensureVisible(bankField);
      await tester.enterText(bankField, '5,000');

      // Cambiar deuda de Tarjeta de Crédito a -CA$600
      final cardField = find.byKey(
        const ValueKey<String>('account_balance_${MockSeedService.accCardId}'),
      );
      await tester.ensureVisible(cardField);
      await tester.enterText(cardField, '-600');
      await tester.pumpAndSettle();

      // Verificar vista previa viva del saldo global inicial:
      // 5,000 - 600 + 300 (Efectivo seed) = 4,700
      final globalPreview = find.byKey(
        const ValueKey<String>('settings_global_balance_preview'),
      );
      expect(
        tester.widget<Text>(globalPreview).data,
        Money.format(Money.fromDollars(4700)),
      );

      // Agregar nueva cuenta "Ahorros CAD" con CA$250
      final addAccountButton = find.byKey(
        const ValueKey<String>('settings_add_account_button'),
      );
      await tester.ensureVisible(addAccountButton);
      await tester.tap(addAccountButton);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('account_dialog_name')),
        'Ahorros CAD',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('account_dialog_balance')),
        '250',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('account_dialog_confirm')),
      );
      await tester.pumpAndSettle();

      // Ahora saldo global inicial debe ser CA$4,950
      expect(
        tester.widget<Text>(globalPreview).data,
        Money.format(Money.fromDollars(4950)),
      );

      // Guardar cambios y regresar a la matriz
      await tester.tap(find.byKey(const ValueKey<String>('settings_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('Flujo de Caja Semanal'), findsOneWidget);

      // Verificar que el repositorio persistió la configuración y las 4 cuentas
      final saved = await repo.loadSnapshot();
      expect(saved.settings.lowBalanceThresholdCents, Money.fromDollars(500));
      expect(saved.accounts.length, 4);
      expect(
        saved.accounts
            .firstWhere((a) => a.id == MockSeedService.accBankId)
            .initialBalanceCents,
        Money.fromDollars(5000),
      );
      expect(
        saved.accounts
            .firstWhere((a) => a.id == MockSeedService.accCardId)
            .initialBalanceCents,
        Money.fromDollars(-600),
      );
      expect(
        saved.accounts.any(
          (a) =>
              a.name == 'Ahorros CAD' &&
              a.initialBalanceCents == Money.fromDollars(250),
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'Limpiar movimientos elimina transacciones y recurrencias conservando estructura, y muestra conceptos archivados con movimientos',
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
      // Archivamos el concepto "Salario" aunque sigue teniendo la regla recurrente activa
      final seedWithArchivedSalary = baseSeed.copyWith(
        concepts: baseSeed.concepts
            .map(
              (c) => c.id == MockSeedService.conceptSalaryId
                  ? c.copyWith(isArchived: true)
                  : c,
            )
            .toList(),
      );
      final repo = InMemoryCashFlowRepository(
        initialData: seedWithArchivedSalary,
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

      // El concepto archivado con movimientos visibles aparece etiquetado para poder borrarlo
      expect(find.text('Salario (Archivado)'), findsOneWidget);

      // Abrir Configuración y ejecutar "Limpiar movimientos" reiniciando saldos a CA$0
      await tester.tap(
        find.byKey(const ValueKey<String>('open_settings_button')),
      );
      await tester.pumpAndSettle();

      final clearBtn = find.byKey(
        const ValueKey<String>('settings_clear_movements_button'),
      );
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('clear_movements_reset_balances')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('confirm_clear_movements_button')),
      );
      await tester.pumpAndSettle();

      final saved = await repo.loadSnapshot();
      expect(saved.transactions, isEmpty);
      expect(saved.recurringRules, isEmpty);
      expect(saved.recurrenceExceptions, isEmpty);
      expect(saved.macroCategories, isNotEmpty);
      expect(saved.categories, isNotEmpty);
      expect(saved.subcategories, isNotEmpty);
      expect(saved.concepts, isNotEmpty);
      expect(
        saved.accounts.every((a) => a.initialBalanceCents == 0),
        isTrue,
      );
    },
  );
}
