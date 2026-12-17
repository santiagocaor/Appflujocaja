import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// La tarjeta de proyectados vencidos no debe desbordar en un móvil de
/// 360 px aunque el monto sea largo (ej. CA$12,345.67).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  testWidgets('proyectado vencido con monto largo cabe a 360 px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final today = DateTime(2026, 12, 14);
    final seed = MockSeedService.createSeedData(referenceToday: today);
    final data = seed.copyWith(
      transactions: <TransactionModel>[
        ...seed.transactions,
        TransactionModel(
          id: 'tx_overdue_long',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 9),
          amountCents: 1234567,
          description: 'Pago grande atrasado',
          status: TransactionStatus.projected,
          accountId: MockSeedService.accBankId,
          conceptId: MockSeedService.conceptRentId,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          todayProvider.overrideWithValue(today),
          cashFlowRepositoryProvider.overrideWithValue(
            InMemoryCashFlowRepository(initialData: data),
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

    expect(
      find.byKey(const ValueKey<String>('confirm_overdue_tx_overdue_long')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // El botón sigue funcionando.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('confirm_overdue_tx_overdue_long')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm_overdue_tx_overdue_long')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('confirm_overdue_tx_overdue_long')),
      findsNothing,
    );
  });
}
