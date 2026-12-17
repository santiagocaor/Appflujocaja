import 'dart:convert';

import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/main.dart';
import 'package:app_flujocaja/models/account_model.dart';
import 'package:app_flujocaja/models/app_settings_model.dart';
import 'package:app_flujocaja/models/category_model.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/macro_category_model.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/subcategory_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/providers/cashflow_providers.dart';
import 'package:app_flujocaja/repositories/cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/in_memory_cash_flow_repository.dart';
import 'package:app_flujocaja/services/backup_service.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  group('BackupService - serialización, schemaVersion y migración', () {
    test(
      'encodeSnapshot y parseBackupJson conservan las 9 colecciones y schemaVersion actual en round-trip',
      () {
        final fixedToday = DateTime(2026, 12, 15);
        final seed = MockSeedService.createSeedData(referenceToday: fixedToday);

        final jsonStr = BackupService.encodeSnapshot(
          seed,
          exportedAt: DateTime.utc(2026, 12, 15, 10, 30),
        );
        final parsed = BackupService.parseBackupJson(jsonStr);

        expect(parsed.schemaVersion, BackupService.currentSchemaVersion);
        expect(parsed.migratedFromLegacySchema, isFalse);
        expect(parsed.exportedAt, DateTime.utc(2026, 12, 15, 10, 30));

        expect(parsed.snapshot.settings, seed.settings);
        expect(parsed.snapshot.accounts, seed.accounts);
        expect(parsed.snapshot.macroCategories, seed.macroCategories);
        expect(parsed.snapshot.categories, seed.categories);
        expect(parsed.snapshot.subcategories, seed.subcategories);
        expect(parsed.snapshot.concepts, seed.concepts);
        expect(parsed.snapshot.transactions, seed.transactions);
        expect(parsed.snapshot.recurringRules, seed.recurringRules);
        expect(parsed.snapshot.recurrenceExceptions, seed.recurrenceExceptions);
      },
    );

    test(
      'importa respaldo v1 (esquema de 2 niveles) y migra automáticamente a 4 niveles',
      () {
        final v1Json = jsonEncode(<String, dynamic>{
          'app': BackupService.appIdentifier,
          'schemaVersion': 1,
          'exportedAt': '2026-12-01T12:00:00.000Z',
          'data': <String, dynamic>{
            'settings': <String, dynamic>{
              'startDate': '2026-12-07',
              'lowBalanceThresholdCents': 10000000,
            },
            'accounts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'acc_1',
                'name': 'Banco',
                'type': 'bank',
                'initialBalanceCents': 200000000,
                'isArchived': false,
              },
            ],
            'categories': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'cat_housing',
                'name': 'Vivienda',
                'type': 'expense',
                'colorValue': 0xFF3949AB,
                'iconCodePoint': 0xe318,
                'sortOrder': 0,
                'isArchived': false,
              },
            ],
            'subcategories': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'sub_rent',
                'categoryId': 'cat_housing',
                'name': 'Arriendo',
                'budgetCents': 140000000,
                'budgetPeriod': 'monthly',
                'sortOrder': 0,
                'isArchived': false,
              },
            ],
            'transactions': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'tx_1',
                'type': 'expense',
                'date': '2026-12-10',
                'amountCents': 135000000,
                'description': 'Pago arriendo',
                'status': 'actual',
                'accountId': 'acc_1',
                'subcategoryId': 'sub_rent',
              },
            ],
            'recurringRules': <Map<String, dynamic>>[],
            'recurrenceExceptions': <Map<String, dynamic>>[],
          },
        });

        final parsed = BackupService.parseBackupJson(v1Json);
        expect(parsed.schemaVersion, 1);
        expect(parsed.migratedFromLegacySchema, isTrue);
        expect(parsed.snapshot.macroCategories.length, 2);
        expect(parsed.snapshot.categories.single.name, 'Vivienda');
        expect(parsed.snapshot.subcategories.single.id, 'cat_housing');
        expect(
          parsed.snapshot.subcategories.single.categoryId,
          parsed.snapshot.categories.single.id,
        );
        expect(parsed.snapshot.concepts.single.id, 'sub_rent');
        expect(parsed.snapshot.concepts.single.subcategoryId, 'cat_housing');
        expect(parsed.snapshot.transactions.single.conceptId, 'sub_rent');
      },
    );

    test(
      'importa respaldo v2 (esquema de 3 niveles) y migra automáticamente a 4 niveles',
      () {
        final v2Json = jsonEncode(<String, dynamic>{
          'app': BackupService.appIdentifier,
          'schemaVersion': 2,
          'exportedAt': '2026-12-10T12:00:00.000Z',
          'data': <String, dynamic>{
            'settings': <String, dynamic>{
              'startDate': '2026-12-07',
              'lowBalanceThresholdCents': 0,
            },
            'accounts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'acc_1',
                'name': 'Banco',
                'type': 'bank',
                'initialBalanceCents': 200000,
                'isArchived': false,
              },
            ],
            'macroCategories': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'macro_fixed',
                'name': 'Gastos Fijos',
                'type': 'expense',
                'colorValue': 0xFF3949AB,
                'iconCodePoint': 0xe318,
                'sortOrder': 0,
                'isArchived': false,
              },
            ],
            'subcategories': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'sub_housing',
                'macroCategoryId': 'macro_fixed',
                'name': 'Vivienda',
                'iconCodePoint': 0xe318,
                'sortOrder': 0,
                'isArchived': false,
              },
            ],
            'concepts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'concept_rent',
                'subcategoryId': 'sub_housing',
                'name': 'Alquiler',
                'budgetCents': 190000,
                'budgetPeriod': 'monthly',
                'sortOrder': 0,
                'isArchived': false,
              },
            ],
            'transactions': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'tx_1',
                'type': 'expense',
                'date': '2026-12-10',
                'amountCents': 185000,
                'description': 'Pago alquiler',
                'status': 'actual',
                'accountId': 'acc_1',
                'conceptId': 'concept_rent',
              },
            ],
            'recurringRules': <Map<String, dynamic>>[],
            'recurrenceExceptions': <Map<String, dynamic>>[],
          },
        });

        final parsed = BackupService.parseBackupJson(v2Json);
        expect(parsed.schemaVersion, 2);
        expect(parsed.migratedFromLegacySchema, isTrue);
        expect(parsed.snapshot.macroCategories.single.id, 'macro_fixed');
        expect(parsed.snapshot.categories.single.macroCategoryId, 'macro_fixed');
        expect(parsed.snapshot.categories.single.name, 'Vivienda');
        expect(parsed.snapshot.subcategories.single.id, 'sub_housing');
        expect(
          parsed.snapshot.subcategories.single.categoryId,
          parsed.snapshot.categories.single.id,
        );
        expect(parsed.snapshot.concepts.single.id, 'concept_rent');
        expect(parsed.snapshot.transactions.single.conceptId, 'concept_rent');
      },
    );

    test('rechaza respaldos inválidos o con schemaVersion futura', () {
      expect(
        () => BackupService.parseBackupJson(''),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parseBackupJson('{no es json'),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parseBackupJson('{"data": {}}'),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parseBackupJson(
          '{"app": "app_flujocaja", "schemaVersion": 99, "data": {}}',
        ),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parseBackupJson(
          '{"app": "otra_app", "schemaVersion": 2, "data": {}}',
        ),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parseBackupJson(
          jsonEncode(<String, dynamic>{
            'app': BackupService.appIdentifier,
            'schemaVersion': 2,
            'data': <String, dynamic>{
              'settings': <String, dynamic>{
                'startDate': '2026-12-07',
                'lowBalanceThresholdCents': 0,
              },
              'accounts': <dynamic>[],
            },
          }),
        ),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('SettingsScreen - exportar e importar respaldo con confirmación previa', () {
    testWidgets(
      'exporta JSON, rechaza entrada inválida, muestra resumen de confirmación e importa respaldo',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixedToday = DateTime(2026, 12, 15);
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

        // Abrir Configuración
        await tester.tap(
          find.byKey(const ValueKey<String>('open_settings_button')),
        );
        await tester.pumpAndSettle();

        // 1. Probar exportación
        final exportBtn = find.byKey(
          const ValueKey<String>('settings_export_backup_button'),
        );
        await tester.ensureVisible(exportBtn);
        await tester.tap(exportBtn);
        await tester.pumpAndSettle();

        expect(find.text('Respaldo JSON exportado'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('copy_backup_json_button')),
          findsOneWidget,
        );
        await tester.tap(find.text('Cerrar'));
        await tester.pumpAndSettle();

        // 2. Preparar respaldo externo distinto para importar
        final importedSnapshot = CashFlowSnapshot(
          settings: AppSettingsModel(
            startDate: DateTime(2026, 12, 7),
            lowBalanceThresholdCents: Money.fromDollars(750000),
          ),
          accounts: <AccountModel>[
            AccountModel(
              id: 'acc_imported_1',
              name: 'Cuenta Importada',
              type: AccountType.bank,
              initialBalanceCents: Money.fromDollars(6500000),
            ),
          ],
          macroCategories: <MacroCategoryModel>[
            MacroCategoryModel(
              id: 'macro_imp_1',
              name: 'Macro Importada',
              type: MacroCategoryType.expense,
              colorValue: const Color(0xFF0F5E78).toARGB32(),
              iconCodePoint: Icons.home_outlined.codePoint,
            ),
          ],
          categories: const <CategoryModel>[
            CategoryModel(
              id: 'cat_imp_1',
              macroCategoryId: 'macro_imp_1',
              name: 'Categoría Importada',
            ),
          ],
          subcategories: const <SubcategoryModel>[
            SubcategoryModel(
              id: 'sub_imp_1',
              categoryId: 'cat_imp_1',
              name: 'Sub Importada',
            ),
          ],
          concepts: const <ConceptModel>[
            ConceptModel(
              id: 'concept_imp_1',
              subcategoryId: 'sub_imp_1',
              name: 'Concepto Importado',
            ),
          ],
          transactions: <TransactionModel>[
            TransactionModel(
              id: 'tx_imp_1',
              type: TransactionType.expense,
              date: DateTime(2026, 12, 10),
              amountCents: Money.fromDollars(150000),
              description: 'Gasto del respaldo',
              status: TransactionStatus.actual,
              accountId: 'acc_imported_1',
              conceptId: 'concept_imp_1',
            ),
          ],
          recurringRules: const <RecurringRuleModel>[],
          recurrenceExceptions: const <RecurrenceExceptionModel>[],
        );
        final validBackupJson = BackupService.encodeSnapshot(importedSnapshot);

        // Abrir diálogo de importación
        final importBtn = find.byKey(
          const ValueKey<String>('settings_import_backup_button'),
        );
        await tester.ensureVisible(importBtn);
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        // Primero probar validación fallida
        await tester.enterText(
          find.byKey(const ValueKey<String>('import_backup_json_field')),
          '{"schemaVersion": 99}',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('validate_import_backup_button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('versión más reciente'), findsOneWidget);

        // Ahora pegar el respaldo válido y validar
        await tester.enterText(
          find.byKey(const ValueKey<String>('import_backup_json_field')),
          validBackupJson,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('validate_import_backup_button')),
        );
        await tester.pumpAndSettle();

        // Verificar diálogo de confirmación previa con aviso y resumen
        expect(find.text('Confirmar importación de respaldo'), findsOneWidget);
        expect(find.text('v4'), findsOneWidget);
        expect(
          find.textContaining('reemplazará todos los datos actuales'),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('confirm_import_backup_button')),
        );
        await tester.pumpAndSettle();

        // Verificar que SettingsScreen y el repositorio muestran los datos importados
        expect(find.text('Cuenta Importada'), findsOneWidget);
        final saved = await repo.loadSnapshot();
        expect(
          saved.settings.lowBalanceThresholdCents,
          Money.fromDollars(750000),
        );
        expect(saved.accounts.single.name, 'Cuenta Importada');
        expect(saved.concepts.single.name, 'Concepto Importado');
        expect(saved.transactions.single.description, 'Gasto del respaldo');
      },
    );
  });
}
