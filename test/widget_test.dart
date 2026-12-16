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
    'Renderiza la matriz de 4 niveles (Macro -> Cat -> Sub -> Concepto), agrupa niveles, navega entre meses y agrega movimiento',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1280);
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

      // Encabezado, semanas de diciembre 2026 cortadas al mes calendario (01-06 .. 28-31 Dic)
      expect(find.text('Flujo de Caja Semanal'), findsOneWidget);
      expect(find.text('Diciembre 2026'), findsOneWidget);
      expect(find.text('01-06 Dic'), findsOneWidget);
      expect(find.text('07-13 Dic'), findsOneWidget);
      expect(find.text('14-20 Dic'), findsOneWidget);
      expect(find.text('21-27 Dic'), findsOneWidget);
      expect(find.text('28-31 Dic'), findsOneWidget);
      expect(find.text('Total Mes'), findsOneWidget);

      expect(find.text('Saldo Inicial'), findsOneWidget);
      expect(find.text('Total Ingresos'), findsOneWidget);
      expect(find.text('Total Gastos'), findsOneWidget);
      expect(find.text('Flujo Neto'), findsOneWidget);
      expect(find.text('Saldo Final'), findsOneWidget);

      // Jerarquía de 4 niveles bajo Ingresos / Gastos
      expect(find.text('Ingresos'), findsOneWidget);
      expect(find.text('Ingresos Laborales'), findsOneWidget);
      expect(find.text('Trabajo'), findsOneWidget);
      expect(find.text('Nómina y extras'), findsOneWidget);
      expect(find.text('Salario'), findsOneWidget);

      expect(find.text('Gastos'), findsOneWidget);
      expect(find.text('Gastos Fijos'), findsOneWidget);
      expect(find.text('Vivienda'), findsOneWidget);
      expect(find.text('Arriendo y servicios'), findsOneWidget);
      expect(find.text('Alquiler'), findsOneWidget);
      expect(find.text('Gastos Variables'), findsOneWidget);
      expect(find.text('Alimentación'), findsOneWidget);
      expect(find.text('Mercado del hogar'), findsOneWidget);
      expect(find.text('Supermercado'), findsOneWidget);

      expect(find.byIcon(Icons.warning_rounded), findsWidgets);

      // Barra de agrupación rápida: Nivel 1 (solo Macro-categorías)
      await tester.tap(find.byKey(const ValueKey<String>('group_level_1')));
      await tester.pumpAndSettle();
      expect(find.text('Ingresos Laborales'), findsOneWidget);
      expect(find.text('Trabajo'), findsNothing);
      expect(find.text('Nómina y extras'), findsNothing);
      expect(find.text('Salario'), findsNothing);

      // Nivel 2 (hasta Categorías)
      await tester.tap(find.byKey(const ValueKey<String>('group_level_2')));
      await tester.pumpAndSettle();
      expect(find.text('Trabajo'), findsOneWidget);
      expect(find.text('Nómina y extras'), findsNothing);
      expect(find.text('Salario'), findsNothing);

      // Nivel 3 (hasta Subcategorías)
      await tester.tap(find.byKey(const ValueKey<String>('group_level_3')));
      await tester.pumpAndSettle();
      expect(find.text('Nómina y extras'), findsOneWidget);
      expect(find.text('Salario'), findsNothing);

      // Nivel 4 (Todo expandido)
      await tester.tap(find.byKey(const ValueKey<String>('group_level_4')));
      await tester.pumpAndSettle();
      expect(find.text('Salario'), findsOneWidget);

      // Colapsar y expandir Subcategoría individual (Nómina y extras -> oculta Salario)
      await tester.tap(
        find.byKey(const ValueKey<String>('row_sub_${MockSeedService.subWorkId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nómina y extras'), findsOneWidget);
      expect(find.text('Salario'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('row_sub_${MockSeedService.subWorkId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Salario'), findsOneWidget);

      // Colapsar y expandir Categoría individual (Trabajo -> oculta Nómina y extras y Salario)
      await tester.tap(
        find.byKey(const ValueKey<String>('row_cat_${MockSeedService.catWorkId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trabajo'), findsOneWidget);
      expect(find.text('Nómina y extras'), findsNothing);
      expect(find.text('Salario'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('row_cat_${MockSeedService.catWorkId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Salario'), findsOneWidget);

      // Colapsar y expandir Macro-categoría (Ingresos Laborales -> oculta Trabajo, Nómina y extras y Salario)
      await tester.tap(
        find.byKey(
          const ValueKey<String>('row_macro_${MockSeedService.macroIncomeWorkId}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trabajo'), findsNothing);
      expect(find.text('Nómina y extras'), findsNothing);
      expect(find.text('Salario'), findsNothing);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('row_macro_${MockSeedService.macroIncomeWorkId}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Salario'), findsOneWidget);

      // Navegar al mes siguiente (Enero 2027) y regresar con "Hoy"
      await tester.tap(find.byTooltip('Mes siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Enero 2027'), findsOneWidget);
      expect(find.text('01-03 Ene'), findsOneWidget);
      expect(find.text('04-10 Ene'), findsOneWidget);

      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(find.text('Diciembre 2026'), findsOneWidget);

      // Tocar una celda de Supermercado (semana 14-20 Dic) para abrir el modal de detalle
      final groceriesCell = find.byKey(
        const ValueKey<String>(
          'cell_${MockSeedService.conceptGroceriesId}_2026-12-14',
        ),
      );
      await tester.ensureVisible(groceriesCell);
      await tester.tap(groceriesCell);
      await tester.pumpAndSettle();

      expect(find.text('Mercado semanal'), findsOneWidget);
      expect(find.text('Agregar aquí'), findsOneWidget);

      // Tocar "+ Agregar aquí" y guardar un nuevo movimiento de CA$40
      await tester.tap(find.text('Agregar aquí'));
      await tester.pumpAndSettle();

      expect(find.text('Registrar movimiento'), findsOneWidget);

      final amountField = find.byKey(const ValueKey<String>('tx_form_amount'));
      await tester.enterText(amountField, '40');
      final descField = find.byKey(
        const ValueKey<String>('tx_form_description'),
      );
      await tester.enterText(descField, 'Frutas adicionales');

      await tester.tap(find.byKey(const ValueKey<String>('tx_form_submit')));
      await tester.pumpAndSettle();

      // La celda pasa de CA$210 a CA$250
      expect(find.text(Money.format(Money.fromDollars(250))), findsWidgets);
    },
  );
}
