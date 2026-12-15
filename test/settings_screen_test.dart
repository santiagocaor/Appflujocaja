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

      // Cambiar umbral mínimo de alerta a $ 500.000
      final thresholdField = find.byKey(
        const ValueKey<String>('settings_threshold_field'),
      );
      await tester.enterText(thresholdField, '500000');

      // Cambiar saldo inicial de Banco Principal a $ 5.000.000
      final bankField = find.byKey(
        const ValueKey<String>('account_balance_${MockSeedService.accBankId}'),
      );
      await tester.ensureVisible(bankField);
      await tester.enterText(bankField, '5000000');

      // Cambiar deuda de Tarjeta de Crédito a -$ 600.000
      final cardField = find.byKey(
        const ValueKey<String>('account_balance_${MockSeedService.accCardId}'),
      );
      await tester.ensureVisible(cardField);
      await tester.enterText(cardField, '-600000');
      await tester.pumpAndSettle();

      // Verificar vista previa viva del saldo global inicial:
      // 5.000.000 - 600.000 + 250.000 (Efectivo seed) = 4.650.000
      final globalPreview = find.byKey(
        const ValueKey<String>('settings_global_balance_preview'),
      );
      expect(
        tester.widget<Text>(globalPreview).data,
        Money.format(Money.fromPesos(4650000)),
      );

      // Agregar nueva cuenta "Nequi" con $ 250.000
      final addAccountButton = find.byKey(
        const ValueKey<String>('settings_add_account_button'),
      );
      await tester.ensureVisible(addAccountButton);
      await tester.tap(addAccountButton);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('account_dialog_name')),
        'Nequi',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('account_dialog_balance')),
        '250000',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('account_dialog_confirm')),
      );
      await tester.pumpAndSettle();

      // Ahora saldo global inicial debe ser $ 4.900.000
      expect(
        tester.widget<Text>(globalPreview).data,
        Money.format(Money.fromPesos(4900000)),
      );

      // Guardar cambios y regresar a la matriz
      await tester.tap(find.byKey(const ValueKey<String>('settings_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('Flujo de Caja Semanal'), findsOneWidget);

      // Verificar que el repositorio persistió la configuración y las 4 cuentas
      final saved = await repo.loadSnapshot();
      expect(saved.settings.lowBalanceThresholdCents, Money.fromPesos(500000));
      expect(saved.accounts.length, 4);
      expect(
        saved.accounts
            .firstWhere((a) => a.id == MockSeedService.accBankId)
            .initialBalanceCents,
        Money.fromPesos(5000000),
      );
      expect(
        saved.accounts
            .firstWhere((a) => a.id == MockSeedService.accCardId)
            .initialBalanceCents,
        Money.fromPesos(-600000),
      );
      expect(
        saved.accounts.any(
          (a) =>
              a.name == 'Nequi' &&
              a.initialBalanceCents == Money.fromPesos(250000),
        ),
        isTrue,
      );
    },
  );
}
