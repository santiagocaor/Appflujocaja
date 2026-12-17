import 'package:flutter/material.dart';

import '../models/category_model.dart';
import '../models/concept_model.dart';
import '../models/macro_category_model.dart';

/// Jerarquía ya convertida al esquema actual de 3 niveles.
class MigratedHierarchy {
  const MigratedHierarchy({
    required this.macroCategories,
    required this.categories,
    required this.concepts,
  });

  final List<MacroCategoryModel> macroCategories;
  final List<CategoryModel> categories;
  final List<ConceptModel> concepts;
}

/// Convierte la jerarquía de esquemas anteriores al actual de 3 niveles
/// (`Macro-categoría → Categoría → Concepto`), preservando los IDs de
/// Macro-categorías, Categorías y Conceptos (los movimientos, recurrencias,
/// presupuestos y planes apuntan al Concepto, así que no cambian):
///
/// - v1 (`categories` con `type` → `subcategories` = conceptos): cada
///   categoría vieja pasa a ser la Categoría `cat_<id>` bajo una Macro por
///   defecto de ingresos o gastos, y sus elementos pasan a ser Conceptos.
/// - v2 (`macroCategories` → `subcategories` con `macroCategoryId` →
///   `concepts`): cada subcategoría pasa a ser la Categoría `cat_<id>`.
/// - v3/v4 (`macroCategories` → `categories` → `subcategories` → `concepts`):
///   se elimina el nivel Subcategoría y sus Conceptos suben a la Categoría.
///
/// Al subir, los Conceptos de una Categoría quedan ordenados por el orden de
/// su antigua Subcategoría y luego por el suyo. Si dos Subcategorías tenían
/// Conceptos con el mismo nombre, se distinguen como `Nombre (Subcategoría)`.
/// Un Concepto de una Subcategoría archivada queda archivado.
class LegacyHierarchyMigration {
  const LegacyHierarchyMigration._();

  static const String defaultIncomeMacroId = 'macro_migrated_income';
  static const String defaultExpenseMacroId = 'macro_migrated_expense';

  /// [data] tiene la forma de la sección `data` de un respaldo (listas de
  /// mapas JSON). [isV1] indica el esquema de 2 niveles.
  static MigratedHierarchy migrate(
    Map<String, dynamic> data, {
    required bool isV1,
  }) {
    final macroCategories = <MacroCategoryModel>[];
    final categories = <CategoryModel>[];
    final subs = <String, _LegacySub>{};

    if (isV1) {
      macroCategories.addAll(<MacroCategoryModel>[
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
      ]);
      for (final map in _maps(data['categories'], 'categories')) {
        final oldId = map['id'] as String;
        final isIncome = (map['type'] as String?) == 'income';
        final category = CategoryModel(
          id: 'cat_$oldId',
          macroCategoryId: isIncome
              ? defaultIncomeMacroId
              : defaultExpenseMacroId,
          name: map['name'] as String,
          iconCodePoint: map['iconCodePoint'] as int?,
          sortOrder: (map['sortOrder'] as int?) ?? 0,
          isArchived: (map['isArchived'] as bool?) ?? false,
        );
        categories.add(category);
        // La categoría vieja era el padre directo de los conceptos.
        subs[oldId] = _LegacySub(
          id: oldId,
          categoryId: category.id,
          name: category.name,
          sortOrder: 0,
          isArchived: false,
        );
      }
      return MigratedHierarchy(
        macroCategories: macroCategories,
        categories: categories,
        concepts: _collapse(_maps(data['subcategories'], 'subcategories'), subs),
      );
    }

    macroCategories.addAll(
      _maps(
        data['macroCategories'],
        'macroCategories',
      ).map(MacroCategoryModel.fromJson),
    );
    categories.addAll(
      _maps(data['categories'], 'categories').map(CategoryModel.fromJson),
    );
    for (final map in _maps(data['subcategories'], 'subcategories')) {
      final id = map['id'] as String;
      final name = map['name'] as String;
      final sortOrder = (map['sortOrder'] as int?) ?? 0;
      final isArchived = (map['isArchived'] as bool?) ?? false;
      var categoryId = map['categoryId'] as String?;
      if (categoryId == null) {
        // v2: la subcategoría colgaba de la Macro-categoría y pasa a ser
        // una Categoría.
        final category = CategoryModel(
          id: 'cat_$id',
          macroCategoryId: map['macroCategoryId'] as String,
          name: name,
          iconCodePoint: map['iconCodePoint'] as int?,
          sortOrder: sortOrder,
          isArchived: isArchived,
        );
        categories.add(category);
        categoryId = category.id;
        subs[id] = _LegacySub(
          id: id,
          categoryId: categoryId,
          name: name,
          sortOrder: 0,
          isArchived: false,
        );
      } else {
        subs[id] = _LegacySub(
          id: id,
          categoryId: categoryId,
          name: name,
          sortOrder: sortOrder,
          isArchived: isArchived,
        );
      }
    }
    return MigratedHierarchy(
      macroCategories: macroCategories,
      categories: categories,
      concepts: _collapse(_maps(data['concepts'], 'concepts'), subs),
    );
  }

  static List<ConceptModel> _collapse(
    List<Map<String, dynamic>> rawConcepts,
    Map<String, _LegacySub> subs,
  ) {
    final subOrder = <String, int>{
      for (final (i, id) in subs.keys.indexed) id: i,
    };
    final entries = <_Entry>[];
    for (final (i, map) in rawConcepts.indexed) {
      final parentId = (map['subcategoryId'] ?? map['categoryId']) as String;
      final sub = subs[parentId];
      final rawPeriod = map['budgetPeriod'] as String?;
      entries.add(
        _Entry(
          index: i,
          sub: sub,
          concept: ConceptModel(
            id: map['id'] as String,
            // Sin subcategoría conocida se deja la referencia tal cual: la
            // validación del respaldo la rechazará si no es una Categoría.
            categoryId: sub?.categoryId ?? parentId,
            name: map['name'] as String,
            budgetCents: map['budgetCents'] as int?,
            budgetPeriod: rawPeriod == null
                ? null
                : BudgetPeriod.fromJson(rawPeriod),
            sortOrder: (map['sortOrder'] as int?) ?? 0,
            isArchived:
                ((map['isArchived'] as bool?) ?? false) ||
                (sub?.isArchived ?? false),
          ),
        ),
      );
    }

    final byCategory = <String, List<_Entry>>{};
    for (final entry in entries) {
      byCategory
          .putIfAbsent(entry.concept.categoryId, () => <_Entry>[])
          .add(entry);
    }

    final result = List<ConceptModel?>.filled(entries.length, null);
    for (final group in byCategory.values) {
      group.sort((a, b) {
        final bySub = (a.sub?.sortOrder ?? 0).compareTo(b.sub?.sortOrder ?? 0);
        if (bySub != 0) return bySub;
        final bySubIndex = (subOrder[a.sub?.id] ?? 0).compareTo(
          subOrder[b.sub?.id] ?? 0,
        );
        if (bySubIndex != 0) return bySubIndex;
        final byConcept = a.concept.sortOrder.compareTo(b.concept.sortOrder);
        if (byConcept != 0) return byConcept;
        return a.index.compareTo(b.index);
      });

      // Nombres repetidos entre subcategorías distintas.
      final subsByName = <String, Set<String?>>{};
      for (final entry in group) {
        subsByName
            .putIfAbsent(_nameKey(entry.concept.name), () => <String?>{})
            .add(entry.sub?.id);
      }

      for (final (order, entry) in group.indexed) {
        final clashes = subsByName[_nameKey(entry.concept.name)]!.length > 1;
        final sub = entry.sub;
        result[entry.index] = entry.concept.copyWith(
          sortOrder: order,
          name: clashes && sub != null
              ? '${entry.concept.name} (${sub.name})'
              : null,
        );
      }
    }
    return List<ConceptModel>.unmodifiable(result.cast<ConceptModel>());
  }

  static String _nameKey(String name) => name.trim().toLowerCase();

  static List<Map<String, dynamic>> _maps(dynamic raw, String fieldName) {
    if (raw == null) return const <Map<String, dynamic>>[];
    if (raw is! List) {
      throw FormatException('El campo "$fieldName" debe ser una lista JSON.');
    }
    return <Map<String, dynamic>>[
      for (final item in raw)
        if (item is Map)
          Map<String, dynamic>.from(item)
        else
          throw FormatException('Elemento inválido dentro de "$fieldName".'),
    ];
  }
}

class _LegacySub {
  const _LegacySub({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.sortOrder,
    required this.isArchived,
  });

  final String id;
  final String categoryId;
  final String name;
  final int sortOrder;
  final bool isArchived;
}

class _Entry {
  const _Entry({required this.index, required this.sub, required this.concept});

  final int index;
  final _LegacySub? sub;
  final ConceptModel concept;
}
