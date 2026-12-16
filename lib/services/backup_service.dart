import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/account_model.dart';
import '../models/app_settings_model.dart';
import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';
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
/// con control de `schemaVersion` y migración automática desde v1 y v2 hacia v3 (4 niveles).
class BackupService {
  const BackupService._();

  static const String appIdentifier = 'app_flujocaja';
  static const int currentSchemaVersion = 3;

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
      },
    };

    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(payload);
    }
    return jsonEncode(payload);
  }

  /// Parsea y valida un respaldo JSON. Soporta `schemaVersion` 1, 2 y 3.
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
