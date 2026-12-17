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

  for (final width in <double>[360, 412]) {
    testWidgets(
      'en móvil (${width.toInt()}px) la cabecera se oculta al desplazar la '
      'matriz y vuelve con "Controles"',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final today = DateTime(2026, 12, 14);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              todayProvider.overrideWithValue(today),
              cashFlowRepositoryProvider.overrideWithValue(
                InMemoryCashFlowRepository(
                  initialData: MockSeedService.createSeedData(
                    referenceToday: today,
                  ),
                ),
              ),
            ],
            child: const AppFlujocaja(),
          ),
        );
        await tester.pumpAndSettle();

        // Arriba: controles visibles, en formato compacto.
        expect(find.byKey(const ValueKey<String>('group_level_1')), findsOne);
        expect(find.byKey(const ValueKey<String>('value_mode_plan')), findsOne);
        expect(find.text('Agrupar:'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('show_matrix_controls')),
          findsNothing,
        );

        // Desplazar la matriz hacia abajo oculta la cabecera.
        await tester.drag(find.text('Salario'), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('group_level_1')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('show_matrix_controls')),
          findsOne,
        );

        // Tocar la franja la vuelve a mostrar.
        await tester.tap(
          find.byKey(const ValueKey<String>('show_matrix_controls')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('group_level_1')), findsOne);

        // Los selectores siguen funcionando en la vista Diferencia.
        await tester.tap(
          find.byKey(const ValueKey<String>('value_mode_difference')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('month_plan_bar')), findsOne);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('en escritorio la cabecera no se oculta', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final today = DateTime(2026, 12, 14);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          todayProvider.overrideWithValue(today),
          cashFlowRepositoryProvider.overrideWithValue(
            InMemoryCashFlowRepository(
              initialData: MockSeedService.createSeedData(
                referenceToday: today,
              ),
            ),
          ),
        ],
        child: const AppFlujocaja(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('Salario'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('group_level_1')), findsOne);
    expect(find.text('Agrupar:'), findsOne);
  });
}
