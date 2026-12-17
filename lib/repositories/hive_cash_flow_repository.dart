import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hive_ce/hive_ce.dart';

import '../core/utils/week_calculator.dart';
import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
import '../models/month_plan_model.dart';
import '../models/recurrence_exception_model.dart';
import '../models/recurring_rule_model.dart';
import '../models/subcategory_model.dart';
import '../models/transaction_model.dart';
import '../services/backup_service.dart';
import '../services/mock_seed_service.dart';
import 'cash_flow_repository.dart';

/// Implementación persistente de [CashFlowRepository] respaldada por `hive_ce`.
///
/// Almacena cada entidad como JSON serializado (`Box<String>`) usando los
/// métodos manuales `toJson`/`fromJson` de cada modelo, sin generación de código.
///
/// Soporta migración automática desde esquemas previos:
/// - v1 (2 niveles: `categories` -> `subcategories`)
/// - v2 (3 niveles: `macro_categories` -> `subcategories` -> `concepts`)
/// hacia el esquema actual de 4 niveles (`macro_categories` -> `categories` ->
/// `subcategories` -> `concepts`) sin perder movimientos ni configuración.
class HiveCashFlowRepository implements CashFlowRepository {
  HiveCashFlowRepository._({
    required Box<String> settingsBox,
    required Box<String> accountsBox,
    required Box<String> macroCategoriesBox,
    required Box<String> categoriesBox,
    required Box<String> subcategoriesBox,
    required Box<String> conceptsBox,
    required Box<String> transactionsBox,
    required Box<String> recurringRulesBox,
    required Box<String> recurrenceExceptionsBox,
    required Box<String> monthPlansBox,
    required Box<String> pendingReplaceBox,
  }) : _settingsBox = settingsBox,
       _accountsBox = accountsBox,
       _macroCategoriesBox = macroCategoriesBox,
       _categoriesBox = categoriesBox,
       _subcategoriesBox = subcategoriesBox,
       _conceptsBox = conceptsBox,
       _transactionsBox = transactionsBox,
       _recurringRulesBox = recurringRulesBox,
       _recurrenceExceptionsBox = recurrenceExceptionsBox,
       _monthPlansBox = monthPlansBox,
       _pendingReplaceBox = pendingReplaceBox;

  static const String _settingsKey = 'app_settings';

  static const String _schemaVersionKey = 'schema_version';

  /// v4 agrega la caja `month_plans` (vacía al migrar desde v3).
  static const String _currentSchemaVersion = '4';

  /// Clave del registro de reemplazo pendiente (ver [replaceAll]).
  static const String _pendingReplaceKey = 'pending_snapshot';

  final Box<String> _settingsBox;
  final Box<String> _accountsBox;
  final Box<String> _macroCategoriesBox;
  final Box<String> _categoriesBox;
  final Box<String> _subcategoriesBox;
  final Box<String> _conceptsBox;
  final Box<String> _transactionsBox;
  final Box<String> _recurringRulesBox;
  final Box<String> _recurrenceExceptionsBox;
  final Box<String> _monthPlansBox;

  /// Guarda la instantánea completa mientras [replaceAll] reescribe las cajas,
  /// para poder terminar el reemplazo si la app se cierra a mitad.
  final Box<String> _pendingReplaceBox;

  static Future<HiveCashFlowRepository> open({
    CashFlowSnapshot Function()? seedDataBuilder,
    String boxPrefix = 'app_flujocaja_',
  }) async {
    final settingsBox = await Hive.openBox<String>('${boxPrefix}settings');
    final accountsBox = await Hive.openBox<String>('${boxPrefix}accounts');
    final macroCategoriesBox = await Hive.openBox<String>(
      '${boxPrefix}macro_categories',
    );
    final categoriesBox = await Hive.openBox<String>('${boxPrefix}categories');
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
    final monthPlansBox = await Hive.openBox<String>(
      '${boxPrefix}month_plans',
    );
    final pendingReplaceBox = await Hive.openBox<String>(
      '${boxPrefix}pending_replace',
    );

    final repo = HiveCashFlowRepository._(
      settingsBox: settingsBox,
      accountsBox: accountsBox,
      macroCategoriesBox: macroCategoriesBox,
      categoriesBox: categoriesBox,
      subcategoriesBox: subcategoriesBox,
      conceptsBox: conceptsBox,
      transactionsBox: transactionsBox,
      recurringRulesBox: recurringRulesBox,
      recurrenceExceptionsBox: recurrenceExceptionsBox,
      monthPlansBox: monthPlansBox,
      pendingReplaceBox: pendingReplaceBox,
    );

    // Si un reemplazo completo quedó a medias (cierre o fallo durante
    // replaceAll), terminarlo con la instantánea guardada antes de cualquier
    // otra comprobación: así nunca se siembran datos de demostración encima
    // de los datos del usuario.
    await repo._resumePendingReplace();

    if (!settingsBox.containsKey(_settingsKey)) {
      final seed = (seedDataBuilder ?? MockSeedService.createSeedData)();
      await repo.replaceAll(seed);
    } else if (settingsBox.get(_schemaVersionKey) != _currentSchemaVersion) {
      final hasLegacyV1Categories = _boxHasLegacyV1Categories(categoriesBox);
      if (hasLegacyV1Categories &&
          macroCategoriesBox.isEmpty &&
          conceptsBox.isEmpty) {
        await _migrateV1TwoLevelBoxes(
          macroCategoriesBox: macroCategoriesBox,
          categoriesBox: categoriesBox,
          subcategoriesBox: subcategoriesBox,
          conceptsBox: conceptsBox,
        );
      } else if (_boxHasLegacyV2Subcategories(subcategoriesBox)) {
        await _migrateV2ThreeLevelBoxes(
          categoriesBox: categoriesBox,
          subcategoriesBox: subcategoriesBox,
        );
      }
      await settingsBox.put(_schemaVersionKey, _currentSchemaVersion);
    }

    return repo;
  }

  static bool _boxHasLegacyV1Categories(Box<String> categoriesBox) {
    for (final raw in categoriesBox.values) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map &&
            decoded.containsKey('type') &&
            !decoded.containsKey('macroCategoryId')) {
          return true;
        }
      } catch (_) {
        // Ignorar entradas corruptas al inspeccionar esquema
      }
    }
    return false;
  }

  static bool _boxHasLegacyV2Subcategories(Box<String> subcategoriesBox) {
    for (final raw in subcategoriesBox.values) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map &&
            decoded['macroCategoryId'] is String &&
            decoded['categoryId'] == null) {
          return true;
        }
      } catch (_) {
        // Ignorar entradas corruptas al inspeccionar esquema
      }
    }
    return false;
  }

  /// Migra esquema v1 (`categories` con `type`, `subcategories` con `categoryId`)
  /// a 4 niveles (`macro_categories` -> `categories` -> `subcategories` -> `concepts`).
  static Future<void> _migrateV1TwoLevelBoxes({
    required Box<String> macroCategoriesBox,
    required Box<String> categoriesBox,
    required Box<String> subcategoriesBox,
    required Box<String> conceptsBox,
  }) async {
    const defaultIncomeMacroId = 'macro_migrated_income';
    const defaultExpenseMacroId = 'macro_migrated_expense';

    final migratedMacros = <MacroCategoryModel>[
      MacroCategoryModel(
        id: defaultIncomeMacroId,
        name: 'Ingresos Principales',
        type: MacroCategoryType.income,
        colorValue: const Color(0xFF0D8A6A).toARGB32(),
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

    final migratedCategories = <CategoryModel>[];
    final migratedSubcategories = <SubcategoryModel>[];
    for (final raw in categoriesBox.values) {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final oldId = map['id'] as String;
      final isIncome = (map['type'] as String?) == 'income';
      final newCatId = 'cat_$oldId';
      migratedCategories.add(
        CategoryModel(
          id: newCatId,
          macroCategoryId: isIncome
              ? defaultIncomeMacroId
              : defaultExpenseMacroId,
          name: map['name'] as String,
          iconCodePoint: map['iconCodePoint'] as int?,
          sortOrder: (map['sortOrder'] as int?) ?? 0,
          isArchived: (map['isArchived'] as bool?) ?? false,
        ),
      );
      migratedSubcategories.add(
        SubcategoryModel(
          id: oldId,
          categoryId: newCatId,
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
          subcategoryId: (map['subcategoryId'] ?? map['categoryId']) as String,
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

    // Orden seguro: persistir primero los nuevos conceptos antes de sobrescribir
    // subcategories/categories, y escribir macroCategories al final.
    await conceptsBox.putAll(<String, String>{
      for (final c in migratedConcepts) c.id: jsonEncode(c.toJson()),
    });
    await subcategoriesBox.clear();
    await subcategoriesBox.putAll(<String, String>{
      for (final s in migratedSubcategories) s.id: jsonEncode(s.toJson()),
    });
    await categoriesBox.clear();
    await categoriesBox.putAll(<String, String>{
      for (final c in migratedCategories) c.id: jsonEncode(c.toJson()),
    });
    await macroCategoriesBox.putAll(<String, String>{
      for (final m in migratedMacros) m.id: jsonEncode(m.toJson()),
    });
  }

  /// Migra esquema v2 (3 niveles: `macro_categories` -> `subcategories` con `macroCategoryId`
  /// -> `concepts`) a 4 niveles creando una Categoría puente por cada Subcategoría v2
  /// y preservando exactamente los IDs de Subcategorías y Conceptos.
  static Future<void> _migrateV2ThreeLevelBoxes({
    required Box<String> categoriesBox,
    required Box<String> subcategoriesBox,
  }) async {
    final migratedCategories = <CategoryModel>[];
    final updatedSubcategories = <SubcategoryModel>[];

    for (final raw in subcategoriesBox.values) {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final subId = map['id'] as String;
      final existingCatId = map['categoryId'] as String?;
      final macroId = map['macroCategoryId'] as String?;
      if (existingCatId != null || macroId == null) continue;

      final catId = 'cat_$subId';
      final name = map['name'] as String;
      final iconCodePoint = map['iconCodePoint'] as int?;
      final sortOrder = (map['sortOrder'] as int?) ?? 0;
      final isArchived = (map['isArchived'] as bool?) ?? false;

      migratedCategories.add(
        CategoryModel(
          id: catId,
          macroCategoryId: macroId,
          name: name,
          iconCodePoint: iconCodePoint,
          sortOrder: sortOrder,
          isArchived: isArchived,
        ),
      );
      updatedSubcategories.add(
        SubcategoryModel(
          id: subId,
          categoryId: catId,
          name: name,
          iconCodePoint: iconCodePoint,
          sortOrder: sortOrder,
          isArchived: isArchived,
        ),
      );
    }

    if (migratedCategories.isEmpty) return;

    // Usar putAll sin clear() para no borrar subcategorías ya migradas a v3.
    await categoriesBox.putAll(<String, String>{
      for (final c in migratedCategories) c.id: jsonEncode(c.toJson()),
    });
    await subcategoriesBox.putAll(<String, String>{
      for (final s in updatedSubcategories) s.id: jsonEncode(s.toJson()),
    });
  }

  Future<void> close() async {
    await _settingsBox.close();
    await _accountsBox.close();
    await _macroCategoriesBox.close();
    await _categoriesBox.close();
    await _subcategoriesBox.close();
    await _conceptsBox.close();
    await _transactionsBox.close();
    await _recurringRulesBox.close();
    await _recurrenceExceptionsBox.close();
    await _monthPlansBox.close();
    await _pendingReplaceBox.close();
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
      categories: await getCategories(),
      subcategories: await getSubcategories(),
      concepts: await getConcepts(),
      transactions: await getTransactions(),
      recurringRules: await getRecurringRules(),
      recurrenceExceptions: await getRecurrenceExceptions(),
      monthPlans: await getMonthPlans(),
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
  Future<List<CategoryModel>> getCategories() async {
    return List<CategoryModel>.unmodifiable(
      _categoriesBox.values.map(
        (raw) => CategoryModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveCategory(CategoryModel category) async {
    await _categoriesBox.put(category.id, jsonEncode(category.toJson()));
  }

  @override
  Future<void> deleteCategory(String id) async {
    await _categoriesBox.delete(id);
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
  Future<List<MonthPlanModel>> getMonthPlans() async {
    return List<MonthPlanModel>.unmodifiable(
      _monthPlansBox.values.map(
        (raw) => MonthPlanModel.fromJson(_decodeMap(raw)),
      ),
    );
  }

  @override
  Future<void> saveMonthPlan(MonthPlanModel plan) async {
    await _monthPlansBox.put(plan.id, jsonEncode(plan.toJson()));
  }

  /// Termina un [replaceAll] interrumpido usando la instantánea guardada.
  Future<void> _resumePendingReplace() async {
    final pending = _pendingReplaceBox.get(_pendingReplaceKey);
    if (pending == null) return;
    final CashFlowSnapshot snapshot;
    try {
      snapshot = _decodePendingSnapshot(pending);
    } catch (_) {
      // Registro ilegible: descartarlo y seguir con lo que haya en las cajas.
      await _pendingReplaceBox.delete(_pendingReplaceKey);
      return;
    }
    await replaceAll(snapshot);
  }

  /// Decodifica la copia escrita por [replaceAll] tal cual, sin las
  /// validaciones de importación de respaldos: es el estado que la app ya
  /// había decidido guardar.
  CashFlowSnapshot _decodePendingSnapshot(String raw) {
    final root = _decodeMap(raw);
    final data = Map<String, dynamic>.from(root['data'] as Map);
    List<T> list<T>(String key, T Function(Map<String, dynamic>) fromJson) =>
        List<T>.unmodifiable(
          (data[key] as List).map(
            (item) => fromJson(Map<String, dynamic>.from(item as Map)),
          ),
        );
    return CashFlowSnapshot(
      settings: AppSettingsModel.fromJson(
        Map<String, dynamic>.from(data['settings'] as Map),
      ),
      accounts: list('accounts', AccountModel.fromJson),
      macroCategories: list('macroCategories', MacroCategoryModel.fromJson),
      categories: list('categories', CategoryModel.fromJson),
      subcategories: list('subcategories', SubcategoryModel.fromJson),
      concepts: list('concepts', ConceptModel.fromJson),
      transactions: list('transactions', TransactionModel.fromJson),
      recurringRules: list('recurringRules', RecurringRuleModel.fromJson),
      recurrenceExceptions: list(
        'recurrenceExceptions',
        RecurrenceExceptionModel.fromJson,
      ),
      // Ausente en copias escritas antes de v4.
      monthPlans: data['monthPlans'] == null
          ? const <MonthPlanModel>[]
          : list('monthPlans', MonthPlanModel.fromJson),
    );
  }

  /// Reemplaza todos los datos por [snapshot].
  ///
  /// Hive no ofrece transacciones entre cajas, así que primero se guarda la
  /// instantánea completa en una caja aparte. Si la app se cierra después de
  /// vaciar las cajas y antes de terminar, al reabrir [open] repite el
  /// reemplazo desde esa copia. Al terminar, la copia se borra.
  @override
  Future<void> replaceAll(CashFlowSnapshot snapshot) async {
    await _pendingReplaceBox.put(
      _pendingReplaceKey,
      BackupService.encodeSnapshot(snapshot, pretty: false),
    );
    await _writeAll(snapshot);
    await _pendingReplaceBox.delete(_pendingReplaceKey);
  }

  Future<void> _writeAll(CashFlowSnapshot snapshot) async {
    await _settingsBox.clear();
    await _accountsBox.clear();
    await _macroCategoriesBox.clear();
    await _categoriesBox.clear();
    await _subcategoriesBox.clear();
    await _conceptsBox.clear();
    await _transactionsBox.clear();
    await _recurringRulesBox.clear();
    await _recurrenceExceptionsBox.clear();
    await _monthPlansBox.clear();

    await _accountsBox.putAll(<String, String>{
      for (final a in snapshot.accounts) a.id: jsonEncode(a.toJson()),
    });
    await _macroCategoriesBox.putAll(<String, String>{
      for (final m in snapshot.macroCategories) m.id: jsonEncode(m.toJson()),
    });
    await _categoriesBox.putAll(<String, String>{
      for (final c in snapshot.categories) c.id: jsonEncode(c.toJson()),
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
    await _monthPlansBox.putAll(<String, String>{
      for (final p in snapshot.monthPlans) p.id: jsonEncode(p.toJson()),
    });
    // Escribir settings y schema_version al final para marcar commit completo.
    await _settingsBox.put(
      _settingsKey,
      jsonEncode(snapshot.settings.toJson()),
    );
    await _settingsBox.put(_schemaVersionKey, _currentSchemaVersion);
  }
}
