import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hive_ce/hive_ce.dart';

import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';
import '../services/mock_seed_service.dart';
import 'cash_flow_repository.dart';

/// Implementación persistente de [CashFlowRepository] respaldada por `hive_ce`.
///
/// Almacena cada entidad como JSON serializado (`Box<String>`) usando los
/// métodos manuales `toJson`/`fromJson` de cada modelo, sin generación de código.
class HiveCashFlowRepository implements CashFlowRepository {
  HiveCashFlowRepository._({
    required Box<String> settingsBox,
    required Box<String> accountsBox,
    required Box<String> macroCategoriesBox,
    required Box<String> subcategoriesBox,
    required Box<String> conceptsBox,
    required Box<String> transactionsBox,
    required Box<String> recurringRulesBox,
    required Box<String> recurrenceExceptionsBox,
  }) : _settingsBox = settingsBox,
       _accountsBox = accountsBox,
       _macroCategoriesBox = macroCategoriesBox,
       _subcategoriesBox = subcategoriesBox,
       _conceptsBox = conceptsBox,
       _transactionsBox = transactionsBox,
       _recurringRulesBox = recurringRulesBox,
       _recurrenceExceptionsBox = recurrenceExceptionsBox;

  static const String _settingsKey = 'app_settings';

  final Box<String> _settingsBox;
  final Box<String> _accountsBox;
  final Box<String> _macroCategoriesBox;
  final Box<String> _subcategoriesBox;
  final Box<String> _conceptsBox;
  final Box<String> _transactionsBox;
  final Box<String> _recurringRulesBox;
  final Box<String> _recurrenceExceptionsBox;

  /// Abre las boxes de Hive. Si no existe configuración guardada (primer arranque),
  /// inicializa el almacenamiento con [seedDataBuilder] (por defecto [MockSeedService]).
  ///
  /// También migra automáticamente datos existentes del esquema previo de 2 niveles
  /// (`categories` -> `subcategories`) al esquema jerárquico de 3 niveles
  /// (`macro_categories` -> `subcategories` -> `concepts`) sin perder movimientos.
  static Future<HiveCashFlowRepository> open({
    CashFlowSnapshot Function()? seedDataBuilder,
    String boxPrefix = 'app_flujocaja_',
  }) async {
    final settingsBox = await Hive.openBox<String>('${boxPrefix}settings');
    final accountsBox = await Hive.openBox<String>('${boxPrefix}accounts');
    final macroCategoriesBox = await Hive.openBox<String>(
      '${boxPrefix}macro_categories',
    );
    final subcategoriesBox = await Hive.openBox<String>(
      '${boxPrefix}subcategories',
    );
    final conceptsBox = await Hive.openBox<String>('${boxPrefix}concepts');
    final transactionsBox = await Hive.openBox<String>(
      '${boxPrefix}transactions',
    );
    final recurringRulesBox = await Hive.openBox<String>(
      '${boxPrefix}recurring_rules',
    );
    final recurrenceExceptionsBox = await Hive.openBox<String>(
      '${boxPrefix}recurrence_exceptions',
    );

    final repo = HiveCashFlowRepository._(
      settingsBox: settingsBox,
      accountsBox: accountsBox,
      macroCategoriesBox: macroCategoriesBox,
      subcategoriesBox: subcategoriesBox,
      conceptsBox: conceptsBox,
      transactionsBox: transactionsBox,
      recurringRulesBox: recurringRulesBox,
      recurrenceExceptionsBox: recurrenceExceptionsBox,
    );

    if (!settingsBox.containsKey(_settingsKey)) {
      final seed = (seedDataBuilder ?? MockSeedService.createSeedData)();
      await repo.replaceAll(seed);
    } else if (macroCategoriesBox.isEmpty && conceptsBox.isEmpty) {
      await _migrateLegacyTwoLevelBoxesIfPresent(
        boxPrefix: boxPrefix,
        macroCategoriesBox: macroCategoriesBox,
        subcategoriesBox: subcategoriesBox,
        conceptsBox: conceptsBox,
      );
    }

    return repo;
  }

  static Future<void> _migrateLegacyTwoLevelBoxesIfPresent({
    required String boxPrefix,
    required Box<String> macroCategoriesBox,
    required Box<String> subcategoriesBox,
    required Box<String> conceptsBox,
  }) async {
    final legacyCategoriesBox = await Hive.openBox<String>(
      '${boxPrefix}categories',
    );
    try {
      if (legacyCategoriesBox.isEmpty) return;

      const defaultIncomeMacroId = 'macro_migrated_income';
      const defaultExpenseMacroId = 'macro_migrated_expense';

      final migratedMacros = <MacroCategoryModel>[
        MacroCategoryModel(
          id: defaultIncomeMacroId,
          name: 'Ingresos Principales',
          type: MacroCategoryType.income,
          colorValue: const Color(0xFF1B8A5A).toARGB32(),
          iconCodePoint: Icons.trending_up.codePoint,
          sortOrder: 0,
        ),
        MacroCategoryModel(
          id: defaultExpenseMacroId,
          name: 'Gastos Generales',
          type: MacroCategoryType.expense,
          colorValue: const Color(0xFF3949AB).toARGB32(),
          iconCodePoint: Icons.receipt_long_outlined.codePoint,
          sortOrder: 1,
        ),
      ];

      final migratedSubcategories = <SubcategoryModel>[];
      for (final raw in legacyCategoriesBox.values) {
        final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        final isIncome = (map['type'] as String?) == 'income';
        migratedSubcategories.add(
          SubcategoryModel(
            id: map['id'] as String,
            macroCategoryId: isIncome
                ? defaultIncomeMacroId
                : defaultExpenseMacroId,
            name: map['name'] as String,
            iconCodePoint: map['iconCodePoint'] as int?,
            sortOrder: (map['sortOrder'] as int?) ?? 0,
            isArchived: (map['isArchived'] as bool?) ?? false,
          ),
        );
      }

      final migratedConcepts = <ConceptModel>[];
      for (final raw in subcategoriesBox.values) {
        final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        final rawPeriod = map['budgetPeriod'] as String?;
        migratedConcepts.add(
          ConceptModel(
            id: map['id'] as String,
            subcategoryId:
                (map['subcategoryId'] ?? map['categoryId']) as String,
            name: map['name'] as String,
            budgetCents: map['budgetCents'] as int?,
            budgetPeriod: rawPeriod == null
                ? null
                : BudgetPeriod.fromJson(rawPeriod),
            sortOrder: (map['sortOrder'] as int?) ?? 0,
            isArchived: (map['isArchived'] as bool?) ?? false,
          ),
        );
      }

      await macroCategoriesBox.putAll(<String, String>{
        for (final m in migratedMacros) m.id: jsonEncode(m.toJson()),
      });
      await subcategoriesBox.clear();
      await subcategoriesBox.putAll(<String, String>{
        for (final s in migratedSubcategories) s.id: jsonEncode(s.toJson()),
      });
      await conceptsBox.putAll(<String, String>{
        for (final c in migratedConcepts) c.id: jsonEncode(c.toJson()),
      });
      await legacyCategoriesBox.clear();
    } finally {
      await legacyCategoriesBox.close();
    }
  }

  /// Cierra todas las boxes abiertas por este repositorio.
  Future<void> close() async {
    await _settingsBox.close();
    await _accountsBox.close();
    await _macroCategoriesBox.close();
    await _subcategoriesBox.close();
    await _conceptsBox.close();
    await _transactionsBox.close();
    await _recurringRulesBox.close();
    await _recurrenceExceptionsBox.close();
  }

  Map<String, dynamic> _decodeMap(String raw) {
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  @override
  Future<CashFlowSnapshot> loadSnapshot() async {
    return CashFlowSnapshot(
      settings: await getSettings(),
      accounts: await getAccounts(),
      macroCategories: await getMacroCategories(),
      subcategories: await getSubcategories(),
      concepts: await getConcepts(),
      transactions: await getTransactions(),
      recurringRules: await getRecurringRules(),
      recurrenceExceptions: await getRecurrenceExceptions(),
    );
  }

  @override
  Future<AppSettingsModel> getSettings() async {
    final raw = _settingsBox.get(_settingsKey);
    if (raw == null) {
      return AppSettingsModel(startDate: WeekCalculator.today());
    }
    return AppSettingsModel.fromJson(_decodeMap(raw));
  }

  @override
  Future<void> saveSettings(AppSettingsModel settings) async {
    await _settingsBox.put(_settingsKey, jsonEncode(settings.toJson()));
  }

  @override
  Future<List<AccountModel>> getAccounts() async {
    return List<AccountModel>.unmodifiable(
      _accountsBox.values.map((raw) => AccountModel.fromJson(_decodeMap(raw))),
    );
  }

  @override
  Future<void> saveAccount(AccountModel account) async {
    await _accountsBox.put(account.id, jsonEncode(account.toJson()));
  }

  @override
  Future<void> deleteAccount(String id) async {
    await _accountsBox.delete(id);
  }

  @override
  Future<List<MacroCategoryModel>> getMacroCategories() async {
    return List<MacroCategoryModel>.unmodifiable(
      _macroCategoriesBox.values.map(
        (raw) => MacroCategoryModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveMacroCategory(MacroCategoryModel macroCategory) async {
    await _macroCategoriesBox.put(
      macroCategory.id,
      jsonEncode(macroCategory.toJson()),
    );
  }

  @override
  Future<void> deleteMacroCategory(String id) async {
    await _macroCategoriesBox.delete(id);
  }

  @override
  Future<List<SubcategoryModel>> getSubcategories() async {
    return List<SubcategoryModel>.unmodifiable(
      _subcategoriesBox.values.map(
        (raw) => SubcategoryModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveSubcategory(SubcategoryModel subcategory) async {
    await _subcategoriesBox.put(
      subcategory.id,
      jsonEncode(subcategory.toJson()),
    );
  }

  @override
  Future<void> deleteSubcategory(String id) async {
    await _subcategoriesBox.delete(id);
  }

  @override
  Future<List<ConceptModel>> getConcepts() async {
    return List<ConceptModel>.unmodifiable(
      _conceptsBox.values.map((raw) => ConceptModel.fromJson(_decodeMap(raw))),
    );
  }

  @override
  Future<void> saveConcept(ConceptModel concept) async {
    await _conceptsBox.put(concept.id, jsonEncode(concept.toJson()));
  }

  @override
  Future<void> deleteConcept(String id) async {
    await _conceptsBox.delete(id);
  }

  @override
  Future<List<TransactionModel>> getTransactions() async {
    return List<TransactionModel>.unmodifiable(
      _transactionsBox.values.map(
        (raw) => TransactionModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveTransaction(TransactionModel transaction) async {
    await _transactionsBox.put(
      transaction.id,
      jsonEncode(transaction.toJson()),
    );
  }

  @override
  Future<void> deleteTransaction(String id) async {
    await _transactionsBox.delete(id);
  }

  @override
  Future<List<RecurringRuleModel>> getRecurringRules() async {
    return List<RecurringRuleModel>.unmodifiable(
      _recurringRulesBox.values.map(
        (raw) => RecurringRuleModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveRecurringRule(RecurringRuleModel rule) async {
    await _recurringRulesBox.put(rule.id, jsonEncode(rule.toJson()));
  }

  @override
  Future<void> deleteRecurringRule(String id) async {
    await _recurringRulesBox.delete(id);
  }

  @override
  Future<List<RecurrenceExceptionModel>> getRecurrenceExceptions() async {
    return List<RecurrenceExceptionModel>.unmodifiable(
      _recurrenceExceptionsBox.values.map(
        (raw) => RecurrenceExceptionModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveRecurrenceException(
    RecurrenceExceptionModel exception,
  ) async {
    await _recurrenceExceptionsBox.put(
      exception.id,
      jsonEncode(exception.toJson()),
    );
  }

  @override
  Future<void> deleteRecurrenceException(String id) async {
    await _recurrenceExceptionsBox.delete(id);
  }

  @override
  Future<void> replaceAll(CashFlowSnapshot snapshot) async {
    await _settingsBox.clear();
    await _accountsBox.clear();
    await _macroCategoriesBox.clear();
    await _subcategoriesBox.clear();
    await _conceptsBox.clear();
    await _transactionsBox.clear();
    await _recurringRulesBox.clear();
    await _recurrenceExceptionsBox.clear();

    await _settingsBox.put(
      _settingsKey,
      jsonEncode(snapshot.settings.toJson()),
    );
    await _accountsBox.putAll(<String, String>{
      for (final a in snapshot.accounts) a.id: jsonEncode(a.toJson()),
    });
    await _macroCategoriesBox.putAll(<String, String>{
      for (final m in snapshot.macroCategories) m.id: jsonEncode(m.toJson()),
    });
    await _subcategoriesBox.putAll(<String, String>{
      for (final s in snapshot.subcategories) s.id: jsonEncode(s.toJson()),
    });
    await _conceptsBox.putAll(<String, String>{
      for (final c in snapshot.concepts) c.id: jsonEncode(c.toJson()),
    });
    await _transactionsBox.putAll(<String, String>{
      for (final t in snapshot.transactions) t.id: jsonEncode(t.toJson()),
    });
    await _recurringRulesBox.putAll(<String, String>{
      for (final r in snapshot.recurringRules) r.id: jsonEncode(r.toJson()),
    });
    await _recurrenceExceptionsBox.putAll(<String, String>{
      for (final e in snapshot.recurrenceExceptions)
        e.id: jsonEncode(e.toJson()),
    });
  }
}
