import 'dart:convert';

import 'package:flutter/material.dart';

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
import '../repositories/cash_flow_repository.dart';

/// Excepción controlada para errores de formato o versión al importar un respaldo.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resultado validado de leer un respaldo JSON antes de sobrescribir los datos.
class ParsedBackup {
  const ParsedBackup({
    required this.schemaVersion,
    required this.snapshot,
    this.exportedAt,
    this.migratedFromLegacySchema = false,
  });

  final int schemaVersion;
  final CashFlowSnapshot snapshot;
  final DateTime? exportedAt;
  final bool migratedFromLegacySchema;
}

/// Servicio puro de exportación e importación de respaldos completos en JSON
/// con control de `schemaVersion` y migración automática desde v1 y v2 hacia 4 niveles (v3); v4 agrega los planes mensuales.
class BackupService {
  const BackupService._();

  static const String appIdentifier = 'app_flujocaja';
  static const int currentSchemaVersion = 4;

  /// Sugiere un nombre de archivo con fecha local (ej. `flujocaja_respaldo_2026-12-15.json`).
  static String suggestedFileName({DateTime? now}) {
    final dt = now ?? DateTime.now();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return 'flujocaja_respaldo_$y-$m-$d.json';
  }

  /// Serializa un [CashFlowSnapshot] completo a JSON con `schemaVersion`.
  static String encodeSnapshot(
    CashFlowSnapshot snapshot, {
    DateTime? exportedAt,
    bool pretty = true,
  }) {
    final payload = <String, dynamic>{
      'app': appIdentifier,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'data': <String, dynamic>{
        'settings': snapshot.settings.toJson(),
        'accounts': snapshot.accounts.map((a) => a.toJson()).toList(),
        'macroCategories': snapshot.macroCategories
            .map((m) => m.toJson())
            .toList(),
        'categories': snapshot.categories.map((c) => c.toJson()).toList(),
        'subcategories': snapshot.subcategories.map((s) => s.toJson()).toList(),
        'concepts': snapshot.concepts.map((c) => c.toJson()).toList(),
        'transactions': snapshot.transactions.map((t) => t.toJson()).toList(),
        'recurringRules': snapshot.recurringRules
            .map((r) => r.toJson())
            .toList(),
        'recurrenceExceptions': snapshot.recurrenceExceptions
            .map((e) => e.toJson())
            .toList(),
        'monthPlans': snapshot.monthPlans.map((p) => p.toJson()).toList(),
      },
    };

    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(payload);
    }
    return jsonEncode(payload);
  }

  /// Parsea y valida un respaldo JSON. Soporta `schemaVersion` 1 a 4 (antes de v4 no hay planes mensuales).
  static ParsedBackup parseBackupJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const BackupFormatException('El contenido JSON está vacío.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (e) {
      throw BackupFormatException(
        'El archivo no contiene un JSON válido (${e.message}).',
      );
    }

    if (decoded is! Map) {
      throw const BackupFormatException(
        'El respaldo debe ser un objeto JSON raíz.',
      );
    }

    final root = Map<String, dynamic>.from(decoded);

    final rawApp = root['app'];
    if (rawApp != null && rawApp != appIdentifier) {
      throw BackupFormatException(
        'Este archivo pertenece a otra aplicación ("$rawApp").',
      );
    }

    final rawVersion = root['schemaVersion'];
    if (rawVersion is! int) {
      throw const BackupFormatException(
        'El respaldo no incluye un campo numérico "schemaVersion".',
      );
    }
    if (rawVersion < 1) {
      throw BackupFormatException(
        'Versión de esquema inválida ($rawVersion).',
      );
    }
    if (rawVersion > currentSchemaVersion) {
      throw BackupFormatException(
        'Este respaldo fue creado con una versión más reciente (v$rawVersion). '
        'Esta app soporta hasta v$currentSchemaVersion.',
      );
    }

    DateTime? exportedAt;
    final rawExportedAt = root['exportedAt'];
    if (rawExportedAt is String && rawExportedAt.isNotEmpty) {
      exportedAt = DateTime.tryParse(rawExportedAt);
    }

    final rawData = root['data'];
    if (rawData is! Map) {
      throw const BackupFormatException(
        'Falta la sección "data" dentro del archivo de respaldo.',
      );
    }
    final data = Map<String, dynamic>.from(rawData);

    try {
      final rawSettings = data['settings'];
      if (rawSettings is! Map) {
        throw const BackupFormatException(
          'Falta la configuración ("settings") en el respaldo.',
        );
      }
      final settings = AppSettingsModel.fromJson(
        Map<String, dynamic>.from(rawSettings),
      );

      final accounts = _parseList(
        data['accounts'],
        'accounts',
        AccountModel.fromJson,
      );
      if (accounts.isEmpty) {
        throw const BackupFormatException(
          'El respaldo debe incluir al menos una cuenta.',
        );
      }

      final List<MacroCategoryModel> macroCategories;
      final List<CategoryModel> categories;
      final List<SubcategoryModel> subcategories;
      final List<ConceptModel> concepts;
      var migratedFromLegacy = false;

      if (rawVersion == 1) {
        migratedFromLegacy = true;
        final migrated = _migrateV1Hierarchy(data);
        macroCategories = migrated.macroCategories;
        categories = migrated.categories;
        subcategories = migrated.subcategories;
        concepts = migrated.concepts;
      } else if (rawVersion == 2) {
        migratedFromLegacy = true;
        final migrated = _migrateV2Hierarchy(data);
        macroCategories = migrated.macroCategories;
        categories = migrated.categories;
        subcategories = migrated.subcategories;
        concepts = migrated.concepts;
      } else {
        macroCategories = _parseList(
          data['macroCategories'],
          'macroCategories',
          MacroCategoryModel.fromJson,
        );
        categories = _parseList(
          data['categories'],
          'categories',
          CategoryModel.fromJson,
        );
        subcategories = _parseList(
          data['subcategories'],
          'subcategories',
          SubcategoryModel.fromJson,
        );
        concepts = _parseList(
          data['concepts'],
          'concepts',
          ConceptModel.fromJson,
        );
      }

      final transactions = _parseList(
        data['transactions'],
        'transactions',
        TransactionModel.fromJson,
      );
      final recurringRules = _parseList(
        data['recurringRules'],
        'recurringRules',
        RecurringRuleModel.fromJson,
      );
      final recurrenceExceptions = _parseList(
        data['recurrenceExceptions'],
        'recurrenceExceptions',
        RecurrenceExceptionModel.fromJson,
      );
      final monthPlans = _parseList(
        data['monthPlans'],
        'monthPlans',
        MonthPlanModel.fromJson,
      );

      _validateReferences(
        accounts: accounts,
        macroCategories: macroCategories,
        categories: categories,
        subcategories: subcategories,
        concepts: concepts,
        transactions: transactions,
        recurringRules: recurringRules,
        recurrenceExceptions: recurrenceExceptions,
        monthPlans: monthPlans,
      );

      return ParsedBackup(
        schemaVersion: rawVersion,
        exportedAt: exportedAt,
        migratedFromLegacySchema: migratedFromLegacy,
        snapshot: CashFlowSnapshot(
          settings: settings,
          accounts: List<AccountModel>.unmodifiable(accounts),
          macroCategories: List<MacroCategoryModel>.unmodifiable(
            macroCategories,
          ),
          categories: List<CategoryModel>.unmodifiable(categories),
          subcategories: List<SubcategoryModel>.unmodifiable(subcategories),
          concepts: List<ConceptModel>.unmodifiable(concepts),
          transactions: List<TransactionModel>.unmodifiable(transactions),
          recurringRules: List<RecurringRuleModel>.unmodifiable(recurringRules),
          recurrenceExceptions: List<RecurrenceExceptionModel>.unmodifiable(
            recurrenceExceptions,
          ),
          monthPlans: List<MonthPlanModel>.unmodifiable(monthPlans),
        ),
      );
    } on BackupFormatException {
      rethrow;
    } catch (e) {
      throw BackupFormatException(
        'Error leyendo los registros del respaldo: $e',
      );
    }
  }

  /// Valida la integridad referencial del respaldo antes de aceptarlo, para no
  /// importar datos que la app no puede mostrar de forma coherente (por ejemplo,
  /// movimientos que suman en los totales semanales pero no tienen fila en la
  /// matriz porque su concepto no existe).
  static void _validateReferences({
    required List<AccountModel> accounts,
    required List<MacroCategoryModel> macroCategories,
    required List<CategoryModel> categories,
    required List<SubcategoryModel> subcategories,
    required List<ConceptModel> concepts,
    required List<TransactionModel> transactions,
    required List<RecurringRuleModel> recurringRules,
    required List<RecurrenceExceptionModel> recurrenceExceptions,
    required List<MonthPlanModel> monthPlans,
  }) {
    Set<String> uniqueIds<T>(
      List<T> items,
      String Function(T) idOf,
      String label,
    ) {
      final ids = <String>{};
      for (final item in items) {
        final id = idOf(item);
        if (!ids.add(id)) {
          throw BackupFormatException('ID duplicado en $label: "$id".');
        }
      }
      return ids;
    }

    final accountIds = uniqueIds(accounts, (a) => a.id, 'cuentas');
    final macroById = <String, MacroCategoryModel>{
      for (final m in macroCategories) m.id: m,
    };
    uniqueIds(macroCategories, (m) => m.id, 'macro-categorías');
    final catById = <String, CategoryModel>{
      for (final c in categories) c.id: c,
    };
    uniqueIds(categories, (c) => c.id, 'categorías');
    final subById = <String, SubcategoryModel>{
      for (final s in subcategories) s.id: s,
    };
    uniqueIds(subcategories, (s) => s.id, 'subcategorías');
    final conceptById = <String, ConceptModel>{
      for (final c in concepts) c.id: c,
    };
    uniqueIds(concepts, (c) => c.id, 'conceptos');
    uniqueIds(transactions, (t) => t.id, 'movimientos');
    final ruleIds = uniqueIds(recurringRules, (r) => r.id, 'recurrencias');
    uniqueIds(recurrenceExceptions, (e) => e.id, 'excepciones de recurrencia');
    // Los planes pueden nombrar conceptos ya eliminados (son una foto del
    // pasado), así que solo se exige un plan por mes.
    uniqueIds(monthPlans, (p) => p.id, 'planes mensuales');

    for (final c in categories) {
      if (!macroById.containsKey(c.macroCategoryId)) {
        throw BackupFormatException(
          'La categoría "${c.name}" apunta a una macro-categoría inexistente.',
        );
      }
    }
    for (final s in subcategories) {
      if (!catById.containsKey(s.categoryId)) {
        throw BackupFormatException(
          'La subcategoría "${s.name}" apunta a una categoría inexistente.',
        );
      }
    }
    for (final c in concepts) {
      if (!subById.containsKey(c.subcategoryId)) {
        throw BackupFormatException(
          'El concepto "${c.name}" apunta a una subcategoría inexistente.',
        );
      }
    }

    MacroCategoryType? macroTypeOfConcept(String conceptId) {
      final concept = conceptById[conceptId];
      final sub = concept == null ? null : subById[concept.subcategoryId];
      final cat = sub == null ? null : catById[sub.categoryId];
      return cat == null ? null : macroById[cat.macroCategoryId]?.type;
    }

    void checkMovement({
      required String label,
      required TransactionType type,
      required String accountId,
      required String? destinationAccountId,
      required String? conceptId,
    }) {
      if (!accountIds.contains(accountId)) {
        throw BackupFormatException('$label usa una cuenta inexistente.');
      }
      if (type == TransactionType.transfer) {
        if (destinationAccountId == null ||
            !accountIds.contains(destinationAccountId) ||
            destinationAccountId == accountId) {
          throw BackupFormatException(
            '$label es una transferencia sin cuenta destino válida.',
          );
        }
        if (conceptId != null) {
          throw BackupFormatException(
            '$label es una transferencia y no debe tener concepto.',
          );
        }
        return;
      }
      if (conceptId == null) {
        throw BackupFormatException('$label no tiene concepto.');
      }
      final macroType = macroTypeOfConcept(conceptId);
      if (macroType == null) {
        throw BackupFormatException('$label usa un concepto inexistente.');
      }
      final expected = macroType == MacroCategoryType.income
          ? TransactionType.income
          : TransactionType.expense;
      if (type != expected) {
        throw BackupFormatException(
          '$label tiene un tipo que no coincide con su macro-categoría.',
        );
      }
      if (destinationAccountId != null) {
        throw BackupFormatException(
          '$label no es una transferencia y no debe tener cuenta destino.',
        );
      }
    }

    for (final t in transactions) {
      checkMovement(
        label: 'El movimiento "${t.description}" (${t.id})',
        type: t.type,
        accountId: t.accountId,
        destinationAccountId: t.destinationAccountId,
        conceptId: t.conceptId,
      );
    }
    final ruleById = <String, RecurringRuleModel>{
      for (final r in recurringRules) r.id: r,
    };
    for (final r in recurringRules) {
      checkMovement(
        label: 'La recurrencia "${r.description}" (${r.id})',
        type: r.type,
        accountId: r.accountId,
        destinationAccountId: r.destinationAccountId,
        conceptId: r.conceptId,
      );
    }
    for (final e in recurrenceExceptions) {
      if (!ruleIds.contains(e.ruleId)) {
        throw BackupFormatException(
          'La excepción "${e.id}" apunta a una recurrencia inexistente.',
        );
      }
      final rule = ruleById[e.ruleId]!;
      final account = e.overrideAccountId ?? rule.accountId;
      final isTransfer = rule.type == TransactionType.transfer;
      checkMovement(
        label: 'La excepción "${e.id}"',
        type: rule.type,
        accountId: account,
        destinationAccountId: isTransfer
            ? (e.overrideDestinationAccountId ?? rule.destinationAccountId)
            : null,
        conceptId: isTransfer ? null : (e.overrideConceptId ?? rule.conceptId),
      );
    }
  }

  static List<T> _parseList<T>(
    dynamic raw,
    String fieldName,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null) return <T>[];
    if (raw is! List) {
      throw BackupFormatException(
        'El campo "$fieldName" debe ser una lista JSON.',
      );
    }
    return raw.map((item) {
      if (item is! Map) {
        throw BackupFormatException(
          'Elemento inválido dentro de "$fieldName".',
        );
      }
      return fromJson(Map<String, dynamic>.from(item));
    }).toList();
  }

  static ({
    List<MacroCategoryModel> macroCategories,
    List<CategoryModel> categories,
    List<SubcategoryModel> subcategories,
    List<ConceptModel> concepts,
  })
  _migrateV1Hierarchy(Map<String, dynamic> data) {
    const defaultIncomeMacroId = 'macro_migrated_income';
    const defaultExpenseMacroId = 'macro_migrated_expense';

    final macroCategories = <MacroCategoryModel>[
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

    final rawLegacyCategories = data['categories'];
    final categories = <CategoryModel>[];
    final subcategories = <SubcategoryModel>[];
    if (rawLegacyCategories != null) {
      if (rawLegacyCategories is! List) {
        throw const BackupFormatException(
          'El campo "categories" debe ser una lista JSON.',
        );
      }
      for (final item in rawLegacyCategories) {
        if (item is! Map) {
          throw const BackupFormatException(
            'Elemento inválido dentro de "categories".',
          );
        }
        final map = Map<String, dynamic>.from(item);
        final oldId = map['id'] as String;
        final newCatId = 'cat_$oldId';
        final isIncome = (map['type'] as String?) == 'income';
        categories.add(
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
        subcategories.add(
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
    }

    final concepts = _parseList(
      data['subcategories'],
      'subcategories',
      ConceptModel.fromJson,
    );

    return (
      macroCategories: macroCategories,
      categories: categories,
      subcategories: subcategories,
      concepts: concepts,
    );
  }

  static ({
    List<MacroCategoryModel> macroCategories,
    List<CategoryModel> categories,
    List<SubcategoryModel> subcategories,
    List<ConceptModel> concepts,
  })
  _migrateV2Hierarchy(Map<String, dynamic> data) {
    final macroCategories = _parseList(
      data['macroCategories'],
      'macroCategories',
      MacroCategoryModel.fromJson,
    );

    final rawSubs = data['subcategories'];
    final categories = <CategoryModel>[];
    final subcategories = <SubcategoryModel>[];
    if (rawSubs != null) {
      if (rawSubs is! List) {
        throw const BackupFormatException(
          'El campo "subcategories" debe ser una lista JSON.',
        );
      }
      for (final item in rawSubs) {
        if (item is! Map) {
          throw const BackupFormatException(
            'Elemento inválido dentro de "subcategories".',
          );
        }
        final map = Map<String, dynamic>.from(item);
        final subId = map['id'] as String;
        final macroId = map['macroCategoryId'] as String;
        final catId = 'cat_$subId';
        final name = map['name'] as String;
        final icon = map['iconCodePoint'] as int?;
        final sort = (map['sortOrder'] as int?) ?? 0;
        final archived = (map['isArchived'] as bool?) ?? false;

        categories.add(
          CategoryModel(
            id: catId,
            macroCategoryId: macroId,
            name: name,
            iconCodePoint: icon,
            sortOrder: sort,
            isArchived: archived,
          ),
        );
        subcategories.add(
          SubcategoryModel(
            id: subId,
            categoryId: catId,
            name: name,
            iconCodePoint: icon,
            sortOrder: sort,
            isArchived: archived,
          ),
        );
      }
    }

    final concepts = _parseList(
      data['concepts'],
      'concepts',
      ConceptModel.fromJson,
    );

    return (
      macroCategories: macroCategories,
      categories: categories,
      subcategories: subcategories,
      concepts: concepts,
    );
  }
}
