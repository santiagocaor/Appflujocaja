import 'dart:convert';
import 'dart:io';

import 'package:app_flujocaja/core/utils/money.dart';
import 'package:app_flujocaja/core/utils/week_calculator.dart';
import 'package:app_flujocaja/models/account_model.dart';
import 'package:app_flujocaja/models/app_settings_model.dart';
import 'package:app_flujocaja/models/category_model.dart';
import 'package:app_flujocaja/models/concept_model.dart';
import 'package:app_flujocaja/models/macro_category_model.dart';
import 'package:app_flujocaja/models/recurrence_exception_model.dart';
import 'package:app_flujocaja/models/recurring_rule_model.dart';
import 'package:app_flujocaja/models/subcategory_model.dart';
import 'package:app_flujocaja/models/transaction_model.dart';
import 'package:app_flujocaja/repositories/cash_flow_repository.dart';
import 'package:app_flujocaja/repositories/hive_cash_flow_repository.dart';
import 'package:app_flujocaja/services/mock_seed_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    await initializeDateFormatting('es_CO', null);
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('app_flujocaja_hive_test_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('HiveCashFlowRepository', () {
    test(
      'siembra datos en primer arranque y persiste cambios tras cerrar y reabrir',
      () async {
        final fixedToday = DateTime(2026, 12, 14);
        final repo1 = await HiveCashFlowRepository.open(
          boxPrefix: 'test_seed_',
          seedDataBuilder: () =>
              MockSeedService.createSeedData(referenceToday: fixedToday),
        );

        final initialSnapshot = await repo1.loadSnapshot();
        expect(initialSnapshot.accounts, isNotEmpty);
        expect(initialSnapshot.macroCategories, isNotEmpty);
        expect(initialSnapshot.categories, isNotEmpty);
        expect(initialSnapshot.subcategories, isNotEmpty);
        expect(initialSnapshot.concepts, isNotEmpty);
        expect(initialSnapshot.recurringRules, isNotEmpty);

        // Modificamos configuración (miércoles -> debe normalizar a lunes) y cuenta
        final updatedSettings = AppSettingsModel(
          startDate: DateTime(2026, 11, 25), // Miércoles -> Lunes 23 Nov 2026
          lowBalanceThresholdCents: Money.fromDollars(250000),
        );
        expect(updatedSettings.startDate, DateTime(2026, 11, 23));

        final updatedBank = initialSnapshot.accounts
            .firstWhere((a) => a.id == MockSeedService.accBankId)
            .copyWith(initialBalanceCents: Money.fromDollars(4200000));

        await repo1.saveSettings(updatedSettings);
        await repo1.saveAccount(updatedBank);
        await repo1.close();

        // Reabrimos el repositorio desde disco (simula reinicio de la app)
        final repo2 = await HiveCashFlowRepository.open(
          boxPrefix: 'test_seed_',
          seedDataBuilder: () =>
              MockSeedService.createSeedData(referenceToday: fixedToday),
        );
        final reloaded = await repo2.loadSnapshot();

        expect(reloaded.settings, updatedSettings);
        expect(
          reloaded.accounts
              .firstWhere((a) => a.id == MockSeedService.accBankId)
              .initialBalanceCents,
          Money.fromDollars(4200000),
        );
        await repo2.close();
      },
    );

    test(
      'persiste CRUD completo de las 9 colecciones (4 niveles jerárquicos) tras reinicio',
      () async {
        final emptySeed = CashFlowSnapshot(
          settings: AppSettingsModel(
            startDate: DateTime(2026, 12, 7),
            lowBalanceThresholdCents: 0,
          ),
          accounts: const <AccountModel>[],
          macroCategories: const <MacroCategoryModel>[],
          categories: const <CategoryModel>[],
          subcategories: const <SubcategoryModel>[],
          concepts: const <ConceptModel>[],
          transactions: const <TransactionModel>[],
          recurringRules: const <RecurringRuleModel>[],
          recurrenceExceptions: const <RecurrenceExceptionModel>[],
        );

        final repo1 = await HiveCashFlowRepository.open(
          boxPrefix: 'test_crud_',
          seedDataBuilder: () => emptySeed,
        );

        const accountA = AccountModel(
          id: 'acc_1',
          name: 'Banco A',
          type: AccountType.bank,
          initialBalanceCents: 150000000,
        );
        const accountB = AccountModel(
          id: 'acc_2',
          name: 'Visa',
          type: AccountType.creditCard,
          initialBalanceCents: -45000000,
        );
        const macro = MacroCategoryModel(
          id: 'macro_1',
          name: 'Gastos Fijos',
          type: MacroCategoryType.expense,
          colorValue: 0xFF1565C0,
          iconCodePoint: 0xe318,
          sortOrder: 1,
        );
        const category = CategoryModel(
          id: 'cat_1',
          macroCategoryId: 'macro_1',
          name: 'Vivienda',
          iconCodePoint: 0xe318,
          sortOrder: 1,
        );
        const subcategory = SubcategoryModel(
          id: 'sub_1',
          categoryId: 'cat_1',
          name: 'Servicios hogar',
          iconCodePoint: 0xe318,
          sortOrder: 1,
        );
        const concept = ConceptModel(
          id: 'concept_1',
          subcategoryId: 'sub_1',
          name: 'Internet',
          budgetCents: 12000000,
          budgetPeriod: BudgetPeriod.monthly,
          sortOrder: 1,
        );
        final tx = TransactionModel(
          id: 'tx_1',
          type: TransactionType.expense,
          date: DateTime(2026, 12, 10),
          amountCents: 9500000,
          description: 'Factura internet',
          status: TransactionStatus.actual,
          accountId: 'acc_1',
          conceptId: 'concept_1',
        );
        final rule = RecurringRuleModel(
          id: 'rule_1',
          type: TransactionType.expense,
          startDate: DateTime(2026, 12, 10),
          frequency: RecurrenceFrequency.monthly,
          dayOfMonth: 10,
          amountCents: 9500000,
          description: 'Internet mensual',
          accountId: 'acc_1',
          conceptId: 'concept_1',
        );
        final exception = RecurrenceExceptionModel(
          id: 'exc_1',
          ruleId: 'rule_1',
          originalDate: DateTime(2027, 1, 10),
          exceptionType: RecurrenceExceptionType.modified,
          overrideDate: DateTime(2027, 1, 12),
          overrideAmountCents: 10000000,
          overrideStatus: TransactionStatus.actual,
        );

        await repo1.saveAccount(accountA);
        await repo1.saveAccount(accountB);
        await repo1.saveMacroCategory(macro);
        await repo1.saveCategory(category);
        await repo1.saveSubcategory(subcategory);
        await repo1.saveConcept(concept);
        await repo1.saveTransaction(tx);
        await repo1.saveRecurringRule(rule);
        await repo1.saveRecurrenceException(exception);

        await repo1.saveAccount(
          const AccountModel(
            id: 'acc_temp',
            name: 'Temporal',
            type: AccountType.cash,
            initialBalanceCents: 10000,
          ),
        );
        await repo1.deleteAccount('acc_temp');
        await repo1.close();

        // Reabrir y verificar round-trip exacto
        final repo2 = await HiveCashFlowRepository.open(
          boxPrefix: 'test_crud_',
          seedDataBuilder: () => emptySeed,
        );
        final snap = await repo2.loadSnapshot();

        expect(snap.accounts.length, 2);
        expect(snap.accounts, containsAll(<AccountModel>[accountA, accountB]));
        expect(snap.macroCategories, <MacroCategoryModel>[macro]);
        expect(snap.categories, <CategoryModel>[category]);
        expect(snap.subcategories, <SubcategoryModel>[subcategory]);
        expect(snap.concepts, <ConceptModel>[concept]);
        expect(snap.transactions, <TransactionModel>[tx]);
        expect(snap.recurringRules, <RecurringRuleModel>[rule]);
        expect(snap.recurrenceExceptions, <RecurrenceExceptionModel>[exception]);

        // Probar replaceAll
        final replaced = CashFlowSnapshot(
          settings: AppSettingsModel(
            startDate: DateTime(2027, 1, 4),
            lowBalanceThresholdCents: Money.fromDollars(100000),
          ),
          accounts: const <AccountModel>[accountA],
          macroCategories: const <MacroCategoryModel>[],
          categories: const <CategoryModel>[],
          subcategories: const <SubcategoryModel>[],
          concepts: const <ConceptModel>[],
          transactions: const <TransactionModel>[],
          recurringRules: const <RecurringRuleModel>[],
          recurrenceExceptions: const <RecurrenceExceptionModel>[],
        );
        await repo2.replaceAll(replaced);
        await repo2.close();

        final repo3 = await HiveCashFlowRepository.open(
          boxPrefix: 'test_crud_',
          seedDataBuilder: () => emptySeed,
        );
        final snapAfterReplace = await repo3.loadSnapshot();
        expect(
          WeekCalculator.isSameDay(
            snapAfterReplace.settings.startDate,
            DateTime(2027, 1, 4),
          ),
          isTrue,
        );
        expect(
          snapAfterReplace.settings.lowBalanceThresholdCents,
          Money.fromDollars(100000),
        );
        expect(snapAfterReplace.accounts, <AccountModel>[accountA]);
        expect(snapAfterReplace.transactions, isEmpty);
        await repo3.close();
      },
    );

    test(
      'migra automáticamente esquema previo de 2 niveles (categories -> subcategories) a 4 niveles sin perder datos',
      () async {
        const prefix = 'test_migrate_v1_';
        final settingsBox = await Hive.openBox<String>('${prefix}settings');
        final legacyCatBox = await Hive.openBox<String>('${prefix}categories');
        final legacySubBox = await Hive.openBox<String>(
          '${prefix}subcategories',
        );
        final txBox = await Hive.openBox<String>('${prefix}transactions');

        await settingsBox.put(
          'app_settings',
          jsonEncode(<String, dynamic>{
            'startDate': '2026-12-07',
            'lowBalanceThresholdCents': 0,
          }),
        );
        await legacyCatBox.put(
          'cat_housing',
          jsonEncode(<String, dynamic>{
            'id': 'cat_housing',
            'name': 'Vivienda',
            'type': 'expense',
            'colorValue': 0xFF3949AB,
            'iconCodePoint': 0xe318,
            'sortOrder': 0,
            'isArchived': false,
          }),
        );
        await legacySubBox.put(
          'sub_rent',
          jsonEncode(<String, dynamic>{
            'id': 'sub_rent',
            'categoryId': 'cat_housing',
            'name': 'Alquiler',
            'budgetCents': 140000000,
            'budgetPeriod': 'monthly',
            'sortOrder': 0,
            'isArchived': false,
          }),
        );
        await txBox.put(
          'tx_old',
          jsonEncode(<String, dynamic>{
            'id': 'tx_old',
            'type': 'expense',
            'date': '2026-12-10',
            'amountCents': 135000000,
            'description': 'Arriendo diciembre',
            'status': 'actual',
            'accountId': 'acc_1',
            'subcategoryId': 'sub_rent',
          }),
        );

        await settingsBox.close();
        await legacyCatBox.close();
        await legacySubBox.close();
        await txBox.close();

        final repo = await HiveCashFlowRepository.open(boxPrefix: prefix);
        final snap = await repo.loadSnapshot();

        expect(snap.macroCategories.length, 2);
        expect(snap.categories.length, 1);
        expect(snap.categories.first.name, 'Vivienda');
        expect(snap.subcategories.length, 1);
        expect(snap.subcategories.first.id, 'cat_housing');
        expect(snap.subcategories.first.categoryId, snap.categories.first.id);
        expect(snap.subcategories.first.name, 'Vivienda');
        expect(snap.concepts.length, 1);
        expect(snap.concepts.first.id, 'sub_rent');
        expect(snap.concepts.first.subcategoryId, 'cat_housing');
        expect(snap.concepts.first.name, 'Alquiler');
        expect(snap.transactions.length, 1);
        expect(snap.transactions.first.conceptId, 'sub_rent');
        await repo.close();
      },
    );

    test(
      'migra automáticamente esquema previo de 3 niveles (v2) a 4 niveles sin perder datos ni IDs',
      () async {
        const prefix = 'test_migrate_v2_';
        final settingsBox = await Hive.openBox<String>('${prefix}settings');
        final macroBox = await Hive.openBox<String>('${prefix}macro_categories');
        final subBox = await Hive.openBox<String>('${prefix}subcategories');
        final conceptBox = await Hive.openBox<String>('${prefix}concepts');
        final txBox = await Hive.openBox<String>('${prefix}transactions');

        await settingsBox.put(
          'app_settings',
          jsonEncode(<String, dynamic>{
            'startDate': '2026-12-07',
            'lowBalanceThresholdCents': 0,
          }),
        );
        await macroBox.put(
          'macro_fixed',
          jsonEncode(<String, dynamic>{
            'id': 'macro_fixed',
            'name': 'Gastos Fijos',
            'type': 'expense',
            'colorValue': 0xFF3949AB,
            'iconCodePoint': 0xe318,
            'sortOrder': 0,
            'isArchived': false,
          }),
        );
        await subBox.put(
          'sub_housing',
          jsonEncode(<String, dynamic>{
            'id': 'sub_housing',
            'macroCategoryId': 'macro_fixed',
            'name': 'Vivienda',
            'iconCodePoint': 0xe318,
            'sortOrder': 0,
            'isArchived': false,
          }),
        );
        await conceptBox.put(
          'concept_rent',
          jsonEncode(<String, dynamic>{
            'id': 'concept_rent',
            'subcategoryId': 'sub_housing',
            'name': 'Alquiler',
            'budgetCents': 190000,
            'budgetPeriod': 'monthly',
            'sortOrder': 0,
            'isArchived': false,
          }),
        );
        await txBox.put(
          'tx_1',
          jsonEncode(<String, dynamic>{
            'id': 'tx_1',
            'type': 'expense',
            'date': '2026-12-10',
            'amountCents': 185000,
            'description': 'Renta dic',
            'status': 'actual',
            'accountId': 'acc_1',
            'conceptId': 'concept_rent',
          }),
        );

        await settingsBox.close();
        await macroBox.close();
        await subBox.close();
        await conceptBox.close();
        await txBox.close();

        final repo = await HiveCashFlowRepository.open(boxPrefix: prefix);
        final snap = await repo.loadSnapshot();

        expect(snap.macroCategories.single.id, 'macro_fixed');
        expect(snap.categories.length, 1);
        expect(snap.categories.single.macroCategoryId, 'macro_fixed');
        expect(snap.categories.single.name, 'Vivienda');
        expect(snap.subcategories.single.id, 'sub_housing');
        expect(snap.subcategories.single.categoryId, snap.categories.single.id);
        expect(snap.concepts.single.id, 'concept_rent');
        expect(snap.concepts.single.subcategoryId, 'sub_housing');
        expect(snap.transactions.single.conceptId, 'concept_rent');
        await repo.close();
      },
    );
  });

  group('Money CAD formato y parseo', () {
    test('formatForInput round-trip y parseo de formatos CAD (coma miles, punto decimal)', () {
      const samples = <int>[
        0,
        50,
        -50,
        150000000,
        -45000000,
        125050,
        -125050,
      ];
      for (final cents in samples) {
        final formatted = Money.formatForInput(cents);
        expect(
          Money.tryParseToCents(formatted),
          cents,
          reason: 'Falló round-trip para $cents ("$formatted")',
        );
      }

      expect(Money.format(185000), r'CA$1,850');
      expect(Money.format(185050), r'CA$1,850.50');
      expect(Money.format(-95025), r'-CA$950.25');
      expect(Money.tryParseToCents('1,500'), 150000);
      expect(Money.tryParseToCents('1,500.50'), 150050);
      expect(Money.tryParseToCents(r'CA$ 1,850.25'), 185025);
      expect(Money.tryParseToCents('-950.75'), -95075);
      expect(Money.tryParseToCents('1500,50'), 150050);
      expect(Money.tryParseToCents('1.500,50'), 150050);
    });
  });
}
