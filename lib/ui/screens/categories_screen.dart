import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../models/category_model.dart';
import '../../models/concept_model.dart';
import '../../models/macro_category_model.dart';
import '../../models/subcategory_model.dart';
import '../../providers/cashflow_providers.dart';
import '../../repositories/cash_flow_repository.dart';

/// Pantalla de gestión jerárquica de 4 niveles:
/// Macro-categoría → Categoría → Subcategoría → Concepto.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  static const _uuid = Uuid();

  MacroCategoryType _selectedType = MacroCategoryType.expense;
  bool _showArchived = false;

  Future<void> _openMacroDialog({
    required CashFlowSnapshot snapshot,
    MacroCategoryModel? existing,
  }) async {
    final result = await showDialog<_MacroDialogResult>(
      context: context,
      builder: (ctx) => _MacroCategoryEditorDialog(
        existing: existing,
        defaultType: _selectedType,
      ),
    );
    if (result == null || !mounted) return;

    final nextOrder = existing?.sortOrder ??
        snapshot.macroCategories
            .where((m) => m.type == result.type)
            .length;

    final model = MacroCategoryModel(
      id: existing?.id ?? 'macro_${_uuid.v4()}',
      name: result.name,
      type: result.type,
      colorValue: result.colorValue,
      iconCodePoint: result.iconCodePoint,
      sortOrder: nextOrder,
      isArchived: existing?.isArchived ?? false,
    );

    await ref.read(cashFlowDataProvider.notifier).saveMacroCategory(model);
  }

  Future<void> _openCategoryDialog({
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel parentMacro,
    CategoryModel? existing,
  }) async {
    final availableMacros = snapshot.macroCategories
        .where((m) => !m.isArchived && m.type == parentMacro.type)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (!availableMacros.any((m) => m.id == parentMacro.id)) {
      availableMacros.insert(0, parentMacro);
    }

    final result = await showDialog<_CategoryDialogResult>(
      context: context,
      builder: (ctx) => _CategoryEditorDialog(
        existing: existing,
        initialMacroId: existing?.macroCategoryId ?? parentMacro.id,
        availableMacros: availableMacros,
        defaultIconCodePoint:
            existing?.iconCodePoint ?? parentMacro.iconCodePoint,
      ),
    );
    if (result == null || !mounted) return;

    final nextOrder = existing?.sortOrder ??
        snapshot.categories
            .where((c) => c.macroCategoryId == result.macroCategoryId)
            .length;

    final model = CategoryModel(
      id: existing?.id ?? 'cat_${_uuid.v4()}',
      macroCategoryId: result.macroCategoryId,
      name: result.name,
      iconCodePoint: result.iconCodePoint,
      sortOrder: nextOrder,
      isArchived: existing?.isArchived ?? false,
    );

    final notifier = ref.read(cashFlowDataProvider.notifier);
    await notifier.saveCategory(model);

    // Si la categoría tenía una única subcategoría espejo con el mismo nombre
    // antiguo, sincronizar su nombre para no reintroducir filas repetidas.
    if (existing != null &&
        existing.name.trim().toLowerCase() != result.name.trim().toLowerCase()) {
      final childSubs = snapshot.subcategories
          .where((s) => s.categoryId == existing.id)
          .toList();
      if (childSubs.length == 1 &&
          childSubs.first.name.trim().toLowerCase() ==
              existing.name.trim().toLowerCase()) {
        await notifier.saveSubcategory(
          childSubs.first.copyWith(name: result.name),
        );
      }
    }
  }

  Future<void> _openSubcategoryDialog({
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel parentMacro,
    required CategoryModel parentCategory,
    SubcategoryModel? existing,
  }) async {
    final macrosOfSameType = <String>{
      for (final m in snapshot.macroCategories)
        if (!m.isArchived && m.type == parentMacro.type) m.id,
    };
    final availableCategories = snapshot.categories
        .where(
          (c) => !c.isArchived && macrosOfSameType.contains(c.macroCategoryId),
        )
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (!availableCategories.any((c) => c.id == parentCategory.id)) {
      availableCategories.insert(0, parentCategory);
    }

    final macroById = <String, MacroCategoryModel>{
      for (final m in snapshot.macroCategories) m.id: m,
    };

    final result = await showDialog<_SubcategoryDialogResult>(
      context: context,
      builder: (ctx) => _SubcategoryEditorDialog(
        existing: existing,
        initialCategoryId: existing?.categoryId ?? parentCategory.id,
        availableCategories: availableCategories,
        macroById: macroById,
        defaultIconCodePoint:
            existing?.iconCodePoint ??
            parentCategory.iconCodePoint ??
            parentMacro.iconCodePoint,
      ),
    );
    if (result == null || !mounted) return;

    final nextOrder = existing?.sortOrder ??
        snapshot.subcategories
            .where((s) => s.categoryId == result.categoryId)
            .length;

    final model = SubcategoryModel(
      id: existing?.id ?? 'sub_${_uuid.v4()}',
      categoryId: result.categoryId,
      name: result.name,
      iconCodePoint: result.iconCodePoint,
      sortOrder: nextOrder,
      isArchived: existing?.isArchived ?? false,
    );

    await ref.read(cashFlowDataProvider.notifier).saveSubcategory(model);
  }

  Future<void> _openConceptDialog({
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel parentMacro,
    required SubcategoryModel parentSub,
    ConceptModel? existing,
  }) async {
    final macrosOfSameType = <String>{
      for (final m in snapshot.macroCategories)
        if (!m.isArchived && m.type == parentMacro.type) m.id,
    };
    final categoriesOfSameType = <String>{
      for (final c in snapshot.categories)
        if (!c.isArchived && macrosOfSameType.contains(c.macroCategoryId)) c.id,
    };
    final availableSubs = snapshot.subcategories
        .where(
          (s) => !s.isArchived && categoriesOfSameType.contains(s.categoryId),
        )
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (!availableSubs.any((s) => s.id == parentSub.id)) {
      availableSubs.insert(0, parentSub);
    }

    final categoryById = <String, CategoryModel>{
      for (final c in snapshot.categories) c.id: c,
    };

    final result = await showDialog<_ConceptDialogResult>(
      context: context,
      builder: (ctx) => _ConceptEditorDialog(
        existing: existing,
        initialSubcategoryId: existing?.subcategoryId ?? parentSub.id,
        availableSubcategories: availableSubs,
        categoryById: categoryById,
        allowBudget: parentMacro.type == MacroCategoryType.expense,
      ),
    );
    if (result == null || !mounted) return;

    final nextOrder = existing?.sortOrder ??
        snapshot.concepts
            .where((c) => c.subcategoryId == result.subcategoryId)
            .length;

    final model = ConceptModel(
      id: existing?.id ?? 'concept_${_uuid.v4()}',
      subcategoryId: result.subcategoryId,
      name: result.name,
      budgetCents: result.budgetCents,
      budgetPeriod: result.budgetPeriod,
      sortOrder: nextOrder,
      isArchived: existing?.isArchived ?? false,
    );

    await ref.read(cashFlowDataProvider.notifier).saveConcept(model);
  }

  bool _isConceptReferenced(CashFlowSnapshot snapshot, String conceptId) {
    return snapshot.transactions.any((t) => t.conceptId == conceptId) ||
        snapshot.recurringRules.any((r) => r.conceptId == conceptId) ||
        snapshot.recurrenceExceptions.any(
          (e) => e.overrideConceptId == conceptId,
        );
  }

  Future<void> _handleDeleteOrArchiveMacro(
    CashFlowSnapshot snapshot,
    MacroCategoryModel macro, {
    bool forceDelete = false,
  }) async {
    final notifier = ref.read(cashFlowDataProvider.notifier);
    if (macro.isArchived && !forceDelete) {
      await notifier.saveMacroCategory(macro.copyWith(isArchived: false));
      return;
    }

    final childCats = snapshot.categories
        .where((c) => c.macroCategoryId == macro.id)
        .toList();
    final catIds = <String>{for (final c in childCats) c.id};
    final childSubs = snapshot.subcategories
        .where((s) => catIds.contains(s.categoryId))
        .toList();
    final subIds = <String>{for (final s in childSubs) s.id};
    final childConcepts = snapshot.concepts
        .where((c) => subIds.contains(c.subcategoryId))
        .toList();

    final hasMovements = childConcepts.any(
      (c) => _isConceptReferenced(snapshot, c.id),
    );

    final childrenSummary =
        childCats.isEmpty && childSubs.isEmpty && childConcepts.isEmpty
        ? null
        : 'También eliminará ${childCats.length} categoría(s), '
              '${childSubs.length} subcategoría(s) y '
              '${childConcepts.length} concepto(s) sin movimientos.';

    final confirmed = await _confirmArchiveOrDelete(
      entityLabel: 'Macro-categoría "${macro.name}"',
      canDeletePermanently: !hasMovements,
      deleteDetails: childrenSummary,
      reasonForArchive:
          'Contiene conceptos con movimientos o recurrencias asociadas. '
          'Se archivará para ocultar sus filas sin perder el historial.',
    );
    if (confirmed != true) return;

    if (hasMovements) {
      await notifier.saveMacroCategory(macro.copyWith(isArchived: true));
    } else {
      for (final concept in childConcepts) {
        await notifier.deleteConcept(concept.id);
      }
      for (final sub in childSubs) {
        await notifier.deleteSubcategory(sub.id);
      }
      for (final cat in childCats) {
        await notifier.deleteCategory(cat.id);
      }
      await notifier.deleteMacroCategory(macro.id);
    }
  }

  Future<void> _handleDeleteOrArchiveCategory(
    CashFlowSnapshot snapshot,
    CategoryModel cat, {
    bool forceDelete = false,
  }) async {
    final notifier = ref.read(cashFlowDataProvider.notifier);
    if (cat.isArchived && !forceDelete) {
      await notifier.saveCategory(cat.copyWith(isArchived: false));
      return;
    }

    final childSubs = snapshot.subcategories
        .where((s) => s.categoryId == cat.id)
        .toList();
    final subIds = <String>{for (final s in childSubs) s.id};
    final childConcepts = snapshot.concepts
        .where((c) => subIds.contains(c.subcategoryId))
        .toList();

    final hasMovements = childConcepts.any(
      (c) => _isConceptReferenced(snapshot, c.id),
    );

    final childrenSummary = childSubs.isEmpty && childConcepts.isEmpty
        ? null
        : 'También eliminará ${childSubs.length} subcategoría(s) y '
              '${childConcepts.length} concepto(s) sin movimientos.';

    final confirmed = await _confirmArchiveOrDelete(
      entityLabel: 'Categoría "${cat.name}"',
      canDeletePermanently: !hasMovements,
      deleteDetails: childrenSummary,
      reasonForArchive:
          'Contiene conceptos con movimientos o recurrencias asociadas. '
          'Se archivará para conservar el historial.',
    );
    if (confirmed != true) return;

    if (hasMovements) {
      await notifier.saveCategory(cat.copyWith(isArchived: true));
    } else {
      for (final concept in childConcepts) {
        await notifier.deleteConcept(concept.id);
      }
      for (final sub in childSubs) {
        await notifier.deleteSubcategory(sub.id);
      }
      await notifier.deleteCategory(cat.id);
    }
  }

  Future<void> _handleDeleteOrArchiveSubcategory(
    CashFlowSnapshot snapshot,
    SubcategoryModel sub, {
    bool forceDelete = false,
  }) async {
    final notifier = ref.read(cashFlowDataProvider.notifier);
    if (sub.isArchived && !forceDelete) {
      await notifier.saveSubcategory(sub.copyWith(isArchived: false));
      return;
    }

    final childConcepts = snapshot.concepts
        .where((c) => c.subcategoryId == sub.id)
        .toList();
    final hasMovements = childConcepts.any(
      (c) => _isConceptReferenced(snapshot, c.id),
    );

    final childrenSummary = childConcepts.isEmpty
        ? null
        : 'También eliminará ${childConcepts.length} concepto(s) sin movimientos.';

    final confirmed = await _confirmArchiveOrDelete(
      entityLabel: 'Subcategoría "${sub.name}"',
      canDeletePermanently: !hasMovements,
      deleteDetails: childrenSummary,
      reasonForArchive:
          'Contiene conceptos con movimientos o recurrencias asociadas. '
          'Se archivará para conservar el historial.',
    );
    if (confirmed != true) return;

    if (hasMovements) {
      await notifier.saveSubcategory(sub.copyWith(isArchived: true));
    } else {
      for (final concept in childConcepts) {
        await notifier.deleteConcept(concept.id);
      }
      await notifier.deleteSubcategory(sub.id);
    }
  }

  Future<void> _handleDeleteOrArchiveConcept(
    CashFlowSnapshot snapshot,
    ConceptModel concept, {
    bool forceDelete = false,
  }) async {
    final notifier = ref.read(cashFlowDataProvider.notifier);
    if (concept.isArchived && !forceDelete) {
      await notifier.saveConcept(concept.copyWith(isArchived: false));
      return;
    }

    final isReferenced = _isConceptReferenced(snapshot, concept.id);

    final confirmed = await _confirmArchiveOrDelete(
      entityLabel: 'Concepto "${concept.name}"',
      canDeletePermanently: !isReferenced,
      reasonForArchive:
          'Tiene movimientos o recurrencias asociadas. Se archivará para '
          'preservar tus saldos históricos.',
    );
    if (confirmed != true) return;

    if (isReferenced) {
      await notifier.saveConcept(concept.copyWith(isArchived: true));
    } else {
      await notifier.deleteConcept(concept.id);
    }
  }

  Future<bool?> _confirmArchiveOrDelete({
    required String entityLabel,
    required bool canDeletePermanently,
    required String reasonForArchive,
    String? deleteDetails,
  }) {
    final deleteMessage = deleteDetails == null
        ? 'Esta acción eliminará permanentemente $entityLabel. ¿Continuar?'
        : 'Esta acción eliminará permanentemente $entityLabel.\n\n'
              '$deleteDetails ¿Continuar?';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          canDeletePermanently ? 'Eliminar $entityLabel' : 'Archivar $entityLabel',
        ),
        content: Text(
          canDeletePermanently ? deleteMessage : reasonForArchive,
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm_hierarchy_delete'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: canDeletePermanently
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    foregroundColor: Theme.of(ctx).colorScheme.onError,
                  )
                : null,
            child: Text(canDeletePermanently ? 'Eliminar' : 'Archivar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshotAsync = ref.watch(cashFlowDataProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: const Text(
          'Macro-categorías y conceptos',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
        actions: <Widget>[
          Tooltip(
            message: _showArchived
                ? 'Ocultar archivados'
                : 'Mostrar archivados',
            child: IconButton(
              key: const ValueKey<String>('toggle_show_archived'),
              onPressed: () => setState(() => _showArchived = !_showArchived),
              icon: Icon(
                _showArchived
                    ? Icons.inventory_2
                    : Icons.inventory_2_outlined,
                color: _showArchived ? theme.colorScheme.primary : null,
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: snapshotAsync.maybeWhen(
        data: (snapshot) => FloatingActionButton.extended(
          key: const ValueKey<String>('add_macro_button'),
          onPressed: () => _openMacroDialog(snapshot: snapshot),
          icon: const Icon(Icons.add),
          label: const Text('Macro-categoría'),
        ),
        orElse: () => null,
      ),
      body: snapshotAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Error cargando jerarquía: $err'),
          ),
        ),
        data: (snapshot) {
          final macrosOfType = snapshot.macroCategories
              .where((m) => m.type == _selectedType)
              .toList();
          final macroIdsOfType = <String>{for (final m in macrosOfType) m.id};
          final catsOfType = snapshot.categories
              .where((c) => macroIdsOfType.contains(c.macroCategoryId))
              .toList();
          final catIdsOfType = <String>{for (final c in catsOfType) c.id};
          final subsOfType = snapshot.subcategories
              .where((s) => catIdsOfType.contains(s.categoryId))
              .toList();
          final subIdsOfType = <String>{for (final s in subsOfType) s.id};
          final conceptsOfType = snapshot.concepts
              .where((c) => subIdsOfType.contains(c.subcategoryId))
              .toList();

          final archivedCount =
              macrosOfType.where((m) => m.isArchived).length +
              catsOfType.where((c) => c.isArchived).length +
              subsOfType.where((s) => s.isArchived).length +
              conceptsOfType.where((c) => c.isArchived).length;

          final macros = macrosOfType
              .where((m) => _showArchived || !m.isArchived)
              .toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

          return Column(
            children: <Widget>[
              Container(
                width: double.infinity,
                color: theme.colorScheme.surface,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SegmentedButton<MacroCategoryType>(
                          segments: const <ButtonSegment<MacroCategoryType>>[
                            ButtonSegment<MacroCategoryType>(
                              value: MacroCategoryType.expense,
                              label: Text('Gastos'),
                              icon: Icon(Icons.arrow_upward),
                            ),
                            ButtonSegment<MacroCategoryType>(
                              value: MacroCategoryType.income,
                              label: Text('Ingresos'),
                              icon: Icon(Icons.arrow_downward),
                            ),
                          ],
                          selected: <MacroCategoryType>{_selectedType},
                          onSelectionChanged: (sel) {
                            setState(() => _selectedType = sel.first);
                          },
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Jerarquía: Macro-categoría → Categoría → Subcategoría → Concepto '
                          '(los movimientos y presupuestos se asignan a cada Concepto).',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (archivedCount > 0) ...<Widget>[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSubtle,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.borderSubtle),
                            ),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.inventory_2_outlined,
                                  size: 16,
                                  color: AppTheme.textSecondary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _showArchived
                                        ? 'Mostrando $archivedCount elemento(s) archivado(s).'
                                        : 'Hay $archivedCount elemento(s) archivado(s) oculto(s).',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: AppTheme.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  key: const ValueKey<String>(
                                    'banner_toggle_archived',
                                  ),
                                  onPressed: () => setState(
                                    () => _showArchived = !_showArchived,
                                  ),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  child: Text(
                                    _showArchived ? 'Ocultar' : 'Mostrar',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: macros.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.account_tree_outlined,
                                size: 44,
                                color: theme.colorScheme.outline,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No hay Macro-categorías de ${_selectedType.labelEs.toLowerCase()}',
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Usa el botón "+ Macro-categoría" para crear la primera.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                        itemCount: macros.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final macro = macros[index];
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 820),
                              child: _buildMacroCard(
                                theme: theme,
                                snapshot: snapshot,
                                macro: macro,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMacroCard({
    required ThemeData theme,
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel macro,
  }) {
    final macroColor = Color(macro.colorValue);
    final categories = snapshot.categories
        .where(
          (c) =>
              c.macroCategoryId == macro.id && (_showArchived || !c.isArchived),
        )
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: AppTheme.cardDecoration(
        borderColor: macro.isArchived
            ? AppTheme.borderSubtle
            : macroColor.withValues(alpha: 0.35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Nivel 1: Macro-categoría
          Container(
            decoration: BoxDecoration(
              color: macroColor.withValues(
                alpha: macro.isArchived ? 0.04 : 0.08,
              ),
              border: Border(
                left: BorderSide(
                  color: macro.isArchived ? AppTheme.textMuted : macroColor,
                  width: 4,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 17,
                  backgroundColor: macroColor.withValues(alpha: 0.18),
                  foregroundColor: macroColor,
                  child: Icon(
                    CategoryIcons.fromCodePoint(macro.iconCodePoint),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              macro.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: macro.isArchived
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (macro.isArchived) ...<Widget>[
                            const SizedBox(width: 6),
                            _TagPill(
                              label: 'Archivada',
                              color: theme.colorScheme.outline,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        'Macro-categoría · ${categories.length} categoría(s)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!macro.isArchived)
                  TextButton.icon(
                    key: ValueKey<String>('add_cat_${macro.id}'),
                    onPressed: () => _openCategoryDialog(
                      snapshot: snapshot,
                      parentMacro: macro,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Categoría'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                IconButton(
                  key: ValueKey<String>('edit_macro_${macro.id}'),
                  onPressed: () =>
                      _openMacroDialog(snapshot: snapshot, existing: macro),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: 'Editar macro-categoría',
                  visualDensity: VisualDensity.compact,
                ),
                if (macro.isArchived)
                  IconButton(
                    key: ValueKey<String>('force_delete_macro_${macro.id}'),
                    onPressed: () => _handleDeleteOrArchiveMacro(
                      snapshot,
                      macro,
                      forceDelete: true,
                    ),
                    icon: Icon(
                      Icons.delete_forever_outlined,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    tooltip: 'Eliminar permanentemente',
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  key: ValueKey<String>('delete_macro_${macro.id}'),
                  onPressed: () =>
                      _handleDeleteOrArchiveMacro(snapshot, macro),
                  icon: Icon(
                    macro.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.delete_outline,
                    size: 18,
                    color: macro.isArchived
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                  tooltip: macro.isArchived
                      ? 'Restaurar'
                      : 'Eliminar o archivar',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          if (categories.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Sin categorías. Agrega una para organizar subcategorías y conceptos.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < categories.length; i++) ...<Widget>[
                    _buildCategoryBlock(
                      theme: theme,
                      snapshot: snapshot,
                      macro: macro,
                      category: categories[i],
                    ),
                    if (i < categories.length - 1) const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCategoryBlock({
    required ThemeData theme,
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel macro,
    required CategoryModel category,
  }) {
    final macroColor = Color(macro.colorValue);
    final subs = snapshot.subcategories
        .where(
          (s) =>
              s.categoryId == category.id && (_showArchived || !s.isArchived),
        )
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final SubcategoryModel? mirrorSub =
        subs.length == 1 &&
            subs.first.name.trim().toLowerCase() ==
                category.name.trim().toLowerCase() &&
            subs.first.isArchived == category.isArchived
        ? subs.first
        : null;

    final mirrorConcepts = mirrorSub == null
        ? const <ConceptModel>[]
        : (snapshot.concepts
              .where(
                (c) =>
                    c.subcategoryId == mirrorSub.id &&
                    (_showArchived || !c.isArchived),
              )
              .toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)));

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppTheme.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Nivel 2: Categoría
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
            child: Row(
              children: <Widget>[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: macroColor.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    CategoryIcons.fromCodePoint(
                      category.iconCodePoint ?? macro.iconCodePoint,
                    ),
                    size: 15,
                    color: macroColor,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              category.name,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: category.isArchived
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (category.isArchived) ...<Widget>[
                            const SizedBox(width: 6),
                            _TagPill(
                              label: 'Archivada',
                              color: theme.colorScheme.outline,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        mirrorSub != null
                            ? 'Categoría · ${mirrorConcepts.length} concepto(s)'
                            : 'Categoría · ${subs.length} subcategoría(s)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!macro.isArchived &&
                    !category.isArchived &&
                    mirrorSub != null)
                  TextButton.icon(
                    key: ValueKey<String>('add_concept_${mirrorSub.id}'),
                    onPressed: () => _openConceptDialog(
                      snapshot: snapshot,
                      parentMacro: macro,
                      parentSub: mirrorSub,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Concepto'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (!macro.isArchived && !category.isArchived)
                  TextButton.icon(
                    key: ValueKey<String>('add_sub_${category.id}'),
                    onPressed: () => _openSubcategoryDialog(
                      snapshot: snapshot,
                      parentMacro: macro,
                      parentCategory: category,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Subcategoría'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                IconButton(
                  key: ValueKey<String>('edit_cat_${category.id}'),
                  onPressed: () => _openCategoryDialog(
                    snapshot: snapshot,
                    parentMacro: macro,
                    existing: category,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  tooltip: 'Editar categoría',
                  visualDensity: VisualDensity.compact,
                ),
                if (category.isArchived)
                  IconButton(
                    key: ValueKey<String>('force_delete_cat_${category.id}'),
                    onPressed: () => _handleDeleteOrArchiveCategory(
                      snapshot,
                      category,
                      forceDelete: true,
                    ),
                    icon: Icon(
                      Icons.delete_forever_outlined,
                      size: 17,
                      color: theme.colorScheme.error,
                    ),
                    tooltip: 'Eliminar permanentemente',
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  key: ValueKey<String>('delete_cat_${category.id}'),
                  onPressed: () =>
                      _handleDeleteOrArchiveCategory(snapshot, category),
                  icon: Icon(
                    category.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.delete_outline,
                    size: 17,
                    color: category.isArchived
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                  tooltip: category.isArchived
                      ? 'Restaurar'
                      : 'Eliminar o archivar',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          if (mirrorSub != null) ...<Widget>[
            if (mirrorConcepts.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(44, 0, 12, 10),
                child: Text(
                  'Sin conceptos todavía.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              )
            else ...<Widget>[
              const Divider(height: 1),
              for (var j = 0; j < mirrorConcepts.length; j++) ...<Widget>[
                _buildConceptRow(
                  theme: theme,
                  snapshot: snapshot,
                  macro: macro,
                  sub: mirrorSub,
                  concept: mirrorConcepts[j],
                ),
                if (j < mirrorConcepts.length - 1)
                  Divider(
                    height: 1,
                    indent: 34,
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                  ),
              ],
            ],
          ] else if (subs.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(44, 0, 12, 10),
              child: Text(
                'Sin subcategorías todavía.',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < subs.length; i++) ...<Widget>[
                    _buildSubcategoryBlock(
                      theme: theme,
                      snapshot: snapshot,
                      macro: macro,
                      category: category,
                      sub: subs[i],
                    ),
                    if (i < subs.length - 1) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubcategoryBlock({
    required ThemeData theme,
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel macro,
    required CategoryModel category,
    required SubcategoryModel sub,
  }) {
    final macroColor = Color(macro.colorValue);
    final concepts = snapshot.concepts
        .where(
          (c) => c.subcategoryId == sub.id && (_showArchived || !c.isArchived),
        )
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Nivel 3: Subcategoría
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            child: Row(
              children: <Widget>[
                Icon(
                  CategoryIcons.fromCodePoint(
                    sub.iconCodePoint ??
                        category.iconCodePoint ??
                        macro.iconCodePoint,
                  ),
                  size: 15,
                  color: macroColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              sub.name,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: sub.isArchived
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (sub.isArchived) ...<Widget>[
                            const SizedBox(width: 6),
                            _TagPill(
                              label: 'Archivada',
                              color: theme.colorScheme.outline,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        'Subcategoría · ${concepts.length} concepto(s)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!macro.isArchived && !category.isArchived && !sub.isArchived)
                  TextButton.icon(
                    key: ValueKey<String>('add_concept_${sub.id}'),
                    onPressed: () => _openConceptDialog(
                      snapshot: snapshot,
                      parentMacro: macro,
                      parentSub: sub,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Concepto'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                IconButton(
                  key: ValueKey<String>('edit_sub_${sub.id}'),
                  onPressed: () => _openSubcategoryDialog(
                    snapshot: snapshot,
                    parentMacro: macro,
                    parentCategory: category,
                    existing: sub,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  tooltip: 'Editar subcategoría',
                  visualDensity: VisualDensity.compact,
                ),
                if (sub.isArchived)
                  IconButton(
                    key: ValueKey<String>('force_delete_sub_${sub.id}'),
                    onPressed: () => _handleDeleteOrArchiveSubcategory(
                      snapshot,
                      sub,
                      forceDelete: true,
                    ),
                    icon: Icon(
                      Icons.delete_forever_outlined,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                    tooltip: 'Eliminar permanentemente',
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  key: ValueKey<String>('delete_sub_${sub.id}'),
                  onPressed: () =>
                      _handleDeleteOrArchiveSubcategory(snapshot, sub),
                  icon: Icon(
                    sub.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.delete_outline,
                    size: 16,
                    color: sub.isArchived
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                  tooltip: sub.isArchived ? 'Restaurar' : 'Eliminar o archivar',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          if (concepts.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 0, 12, 10),
              child: Text(
                'Sin conceptos todavía.',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            )
          else ...<Widget>[
            const Divider(height: 1),
            for (var j = 0; j < concepts.length; j++) ...<Widget>[
              _buildConceptRow(
                theme: theme,
                snapshot: snapshot,
                macro: macro,
                sub: sub,
                concept: concepts[j],
              ),
              if (j < concepts.length - 1)
                Divider(
                  height: 1,
                  indent: 34,
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.5,
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildConceptRow({
    required ThemeData theme,
    required CashFlowSnapshot snapshot,
    required MacroCategoryModel macro,
    required SubcategoryModel sub,
    required ConceptModel concept,
  }) {
    final hasBudget =
        concept.budgetCents != null && concept.budgetPeriod != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 6, 6, 6),
      child: Row(
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: Color(macro.colorValue).withValues(alpha: 0.7),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  concept.name,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    decoration: concept.isArchived
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                if (hasBudget)
                  _TagPill(
                    label:
                        '${Money.format(concept.budgetCents!)} / ${concept.budgetPeriod!.labelEs}',
                    color: theme.colorScheme.primary,
                  ),
                if (concept.isArchived)
                  _TagPill(
                    label: 'Archivado',
                    color: theme.colorScheme.outline,
                  ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('edit_concept_${concept.id}'),
            onPressed: () => _openConceptDialog(
              snapshot: snapshot,
              parentMacro: macro,
              parentSub: sub,
              existing: concept,
            ),
            icon: const Icon(Icons.edit_outlined, size: 16),
            tooltip: 'Editar concepto',
            visualDensity: VisualDensity.compact,
          ),
          if (concept.isArchived)
            IconButton(
              key: ValueKey<String>('force_delete_concept_${concept.id}'),
              onPressed: () => _handleDeleteOrArchiveConcept(
                snapshot,
                concept,
                forceDelete: true,
              ),
              icon: Icon(
                Icons.delete_forever_outlined,
                size: 16,
                color: theme.colorScheme.error,
              ),
              tooltip: 'Eliminar permanentemente',
              visualDensity: VisualDensity.compact,
            ),
          IconButton(
            key: ValueKey<String>('delete_concept_${concept.id}'),
            onPressed: () => _handleDeleteOrArchiveConcept(snapshot, concept),
            icon: Icon(
              concept.isArchived
                  ? Icons.unarchive_outlined
                  : Icons.delete_outline,
              size: 16,
              color: concept.isArchived
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
            ),
            tooltip: concept.isArchived ? 'Restaurar' : 'Eliminar o archivar',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// =============================================================================
// Diálogos con ciclo de vida propio de TextEditingController
// =============================================================================

class _MacroDialogResult {
  const _MacroDialogResult({
    required this.name,
    required this.type,
    required this.colorValue,
    required this.iconCodePoint,
  });

  final String name;
  final MacroCategoryType type;
  final int colorValue;
  final int iconCodePoint;
}

class _MacroCategoryEditorDialog extends StatefulWidget {
  const _MacroCategoryEditorDialog({
    required this.existing,
    required this.defaultType,
  });

  final MacroCategoryModel? existing;
  final MacroCategoryType defaultType;

  @override
  State<_MacroCategoryEditorDialog> createState() =>
      _MacroCategoryEditorDialogState();
}

class _MacroCategoryEditorDialogState
    extends State<_MacroCategoryEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late MacroCategoryType _type;
  late int _colorValue;
  late int _iconCodePoint;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameController = TextEditingController(text: ex?.name ?? '');
    _type = ex?.type ?? widget.defaultType;
    _colorValue =
        ex?.colorValue ??
        (_type == MacroCategoryType.income
            ? CategoryIcons.colorPalette.first.toARGB32()
            : CategoryIcons.colorPalette[3].toARGB32());
    _iconCodePoint = ex?.iconCodePoint ?? Icons.folder_outlined.codePoint;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      _MacroDialogResult(
        name: _nameController.text.trim(),
        type: _type,
        colorValue: _colorValue,
        iconCodePoint: _iconCodePoint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(isNew ? 'Nueva Macro-categoría' : 'Editar Macro-categoría'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  key: const ValueKey<String>('macro_dialog_name'),
                  controller: _nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre',
                    hintText: 'Ej. Gastos Fijos, Ingresos Pasivos',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Ingresa un nombre'
                      : null,
                ),
                if (isNew) ...<Widget>[
                  const SizedBox(height: 14),
                  SegmentedButton<MacroCategoryType>(
                    segments: const <ButtonSegment<MacroCategoryType>>[
                      ButtonSegment(
                        value: MacroCategoryType.expense,
                        label: Text('Gasto'),
                      ),
                      ButtonSegment(
                        value: MacroCategoryType.income,
                        label: Text('Ingreso'),
                      ),
                    ],
                    selected: <MacroCategoryType>{_type},
                    onSelectionChanged: (sel) =>
                        setState(() => _type = sel.first),
                  ),
                ],
                const SizedBox(height: 14),
                Text('Color', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CategoryIcons.colorPalette.map((color) {
                    final argb = color.toARGB32();
                    final selected = argb == _colorValue;
                    return InkWell(
                      onTap: () => setState(() => _colorValue = argb),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: selected
                              ? Border.all(
                                  color: theme.colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 16,
                              )
                            : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text('Ícono', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: CategoryIcons.palette.map((icon) {
                    final selected = icon.codePoint == _iconCodePoint;
                    return InkWell(
                      onTap: () =>
                          setState(() => _iconCodePoint = icon.codePoint),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: selected
                              ? Color(_colorValue).withValues(alpha: 0.16)
                              : theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected
                                ? Color(_colorValue)
                                : theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 18,
                          color: selected
                              ? Color(_colorValue)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('macro_dialog_confirm'),
          onPressed: _submit,
          child: Text(isNew ? 'Crear' : 'Guardar'),
        ),
      ],
    );
  }
}

class _CategoryDialogResult {
  const _CategoryDialogResult({
    required this.name,
    required this.macroCategoryId,
    required this.iconCodePoint,
  });

  final String name;
  final String macroCategoryId;
  final int iconCodePoint;
}

class _CategoryEditorDialog extends StatefulWidget {
  const _CategoryEditorDialog({
    required this.existing,
    required this.initialMacroId,
    required this.availableMacros,
    required this.defaultIconCodePoint,
  });

  final CategoryModel? existing;
  final String initialMacroId;
  final List<MacroCategoryModel> availableMacros;
  final int defaultIconCodePoint;

  @override
  State<_CategoryEditorDialog> createState() => _CategoryEditorDialogState();
}

class _CategoryEditorDialogState extends State<_CategoryEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late String _macroCategoryId;
  late int _iconCodePoint;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _macroCategoryId = widget.initialMacroId;
    _iconCodePoint = widget.defaultIconCodePoint;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      _CategoryDialogResult(
        name: _nameController.text.trim(),
        macroCategoryId: _macroCategoryId,
        iconCodePoint: _iconCodePoint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(isNew ? 'Nueva Categoría' : 'Editar Categoría'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _macroCategoryId,
                  decoration: const InputDecoration(
                    labelText: 'Macro-categoría',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.availableMacros
                      .map(
                        (m) => DropdownMenuItem<String>(
                          value: m.id,
                          child: Text(
                            m.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _macroCategoryId = v);
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('cat_dialog_name'),
                  controller: _nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de la categoría',
                    hintText: 'Ej. Hogar, Alimentación, Movilidad',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Ingresa un nombre'
                      : null,
                ),
                const SizedBox(height: 14),
                Text('Ícono', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: CategoryIcons.palette.map((icon) {
                    final selected = icon.codePoint == _iconCodePoint;
                    return InkWell(
                      onTap: () =>
                          setState(() => _iconCodePoint = icon.codePoint),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primary.withValues(
                                  alpha: 0.14,
                                )
                              : theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 18,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('cat_dialog_confirm'),
          onPressed: _submit,
          child: Text(isNew ? 'Crear' : 'Guardar'),
        ),
      ],
    );
  }
}

class _SubcategoryDialogResult {
  const _SubcategoryDialogResult({
    required this.name,
    required this.categoryId,
    required this.iconCodePoint,
  });

  final String name;
  final String categoryId;
  final int iconCodePoint;
}

class _SubcategoryEditorDialog extends StatefulWidget {
  const _SubcategoryEditorDialog({
    required this.existing,
    required this.initialCategoryId,
    required this.availableCategories,
    required this.macroById,
    required this.defaultIconCodePoint,
  });

  final SubcategoryModel? existing;
  final String initialCategoryId;
  final List<CategoryModel> availableCategories;
  final Map<String, MacroCategoryModel> macroById;
  final int defaultIconCodePoint;

  @override
  State<_SubcategoryEditorDialog> createState() =>
      _SubcategoryEditorDialogState();
}

class _SubcategoryEditorDialogState extends State<_SubcategoryEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late String _categoryId;
  late int _iconCodePoint;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _categoryId = widget.initialCategoryId;
    _iconCodePoint = widget.defaultIconCodePoint;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      _SubcategoryDialogResult(
        name: _nameController.text.trim(),
        categoryId: _categoryId,
        iconCodePoint: _iconCodePoint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(isNew ? 'Nueva Subcategoría' : 'Editar Subcategoría'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _categoryId,
                  decoration: const InputDecoration(
                    labelText: 'Categoría',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.availableCategories.map((cat) {
                    final macroName =
                        widget.macroById[cat.macroCategoryId]?.name ?? '';
                    return DropdownMenuItem<String>(
                      value: cat.id,
                      child: Text(
                        macroName.isEmpty
                            ? cat.name
                            : '$macroName › ${cat.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _categoryId = v);
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('sub_dialog_name'),
                  controller: _nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de la subcategoría',
                    hintText: 'Ej. Vivienda, Servicios del hogar, Salud',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Ingresa un nombre'
                      : null,
                ),
                const SizedBox(height: 14),
                Text('Ícono', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: CategoryIcons.palette.map((icon) {
                    final selected = icon.codePoint == _iconCodePoint;
                    return InkWell(
                      onTap: () =>
                          setState(() => _iconCodePoint = icon.codePoint),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primary.withValues(
                                  alpha: 0.14,
                                )
                              : theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 18,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('sub_dialog_confirm'),
          onPressed: _submit,
          child: Text(isNew ? 'Crear' : 'Guardar'),
        ),
      ],
    );
  }
}

class _ConceptDialogResult {
  const _ConceptDialogResult({
    required this.name,
    required this.subcategoryId,
    this.budgetCents,
    this.budgetPeriod,
  });

  final String name;
  final String subcategoryId;
  final int? budgetCents;
  final BudgetPeriod? budgetPeriod;
}

class _ConceptEditorDialog extends StatefulWidget {
  const _ConceptEditorDialog({
    required this.existing,
    required this.initialSubcategoryId,
    required this.availableSubcategories,
    required this.categoryById,
    required this.allowBudget,
  });

  final ConceptModel? existing;
  final String initialSubcategoryId;
  final List<SubcategoryModel> availableSubcategories;
  final Map<String, CategoryModel> categoryById;
  final bool allowBudget;

  @override
  State<_ConceptEditorDialog> createState() => _ConceptEditorDialogState();
}

class _ConceptEditorDialogState extends State<_ConceptEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _budgetController;
  late String _subcategoryId;
  late bool _hasBudget;
  late BudgetPeriod _budgetPeriod;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameController = TextEditingController(text: ex?.name ?? '');
    _subcategoryId = widget.initialSubcategoryId;
    _hasBudget = widget.allowBudget && ex?.budgetCents != null;
    _budgetPeriod = ex?.budgetPeriod ?? BudgetPeriod.monthly;
    _budgetController = TextEditingController(
      text: ex?.budgetCents != null ? Money.formatForInput(ex!.budgetCents!) : '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    int? budgetCents;
    BudgetPeriod? budgetPeriod;
    if (_hasBudget) {
      budgetCents = Money.tryParseToCents(_budgetController.text);
      budgetPeriod = _budgetPeriod;
    }
    Navigator.of(context).pop(
      _ConceptDialogResult(
        name: _nameController.text.trim(),
        subcategoryId: _subcategoryId,
        budgetCents: budgetCents,
        budgetPeriod: budgetPeriod,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return AlertDialog(
      title: Text(isNew ? 'Nuevo Concepto' : 'Editar Concepto'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _subcategoryId,
                  decoration: const InputDecoration(
                    labelText: 'Subcategoría',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.availableSubcategories.map((sub) {
                    final catName =
                        widget.categoryById[sub.categoryId]?.name ?? '';
                    final sameName =
                        catName.trim().toLowerCase() ==
                        sub.name.trim().toLowerCase();
                    return DropdownMenuItem<String>(
                      value: sub.id,
                      child: Text(
                        catName.isEmpty || sameName
                            ? sub.name
                            : '$catName › ${sub.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _subcategoryId = v);
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey<String>('concept_dialog_name'),
                  controller: _nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del concepto',
                    hintText: 'Ej. Alquiler, Gas, Internet, Bonificación',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Ingresa un nombre'
                      : null,
                ),
                const SizedBox(height: 12),
                if (widget.allowBudget) ...<Widget>[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Definir presupuesto'),
                    subtitle: const Text(
                      'Resalta en ámbar cuando se supera el límite',
                    ),
                    value: _hasBudget,
                    onChanged: (v) => setState(() => _hasBudget = v),
                  ),
                ] else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.incomeSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.income.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: AppTheme.income,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tras crear este concepto, registra sus pagos semanales, '
                            'quincenales o mensuales con "+ Movimiento" en la matriz.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (widget.allowBudget && _hasBudget) ...<Widget>[
                  const SizedBox(height: 8),
                  TextFormField(
                    key: const ValueKey<String>('concept_dialog_budget'),
                    controller: _budgetController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Monto de presupuesto (CAD)',
                      prefixText: r'CA$ ',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (!_hasBudget) return null;
                      final parsed = Money.tryParseToCents(value ?? '');
                      if (parsed == null || parsed <= 0) {
                        return 'Ingresa un monto válido mayor que 0';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<BudgetPeriod>(
                    segments: const <ButtonSegment<BudgetPeriod>>[
                      ButtonSegment(
                        value: BudgetPeriod.weekly,
                        label: Text('Semanal'),
                      ),
                      ButtonSegment(
                        value: BudgetPeriod.monthly,
                        label: Text('Mensual'),
                      ),
                    ],
                    selected: <BudgetPeriod>{_budgetPeriod},
                    onSelectionChanged: (sel) =>
                        setState(() => _budgetPeriod = sel.first),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey<String>('concept_dialog_confirm'),
          onPressed: _submit,
          child: Text(isNew ? 'Crear' : 'Guardar'),
        ),
      ],
    );
  }
}
