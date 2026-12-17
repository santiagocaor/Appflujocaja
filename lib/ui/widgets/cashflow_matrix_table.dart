import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/category_model.dart';
import '../../models/concept_model.dart';
import '../../models/macro_category_model.dart';
import '../../models/subcategory_model.dart';
import '../../providers/cashflow_providers.dart';
import 'cell_detail_modal.dart';

enum _MatrixRowKind {
  header,
  summaryOpening,
  summaryIncome,
  summaryExpense,
  summaryNetFlow,
  summaryClosing,
  sectionIncome,
  sectionExpense,
  macroCategory,
  category,
  subcategory,
  concept,
  transfers,
}

class _MatrixRowSpec {
  const _MatrixRowSpec({
    required this.kind,
    this.macroCategory,
    this.category,
    this.subcategory,
    this.concept,
  });

  final _MatrixRowKind kind;
  final MacroCategoryModel? macroCategory;
  final CategoryModel? category;
  final SubcategoryModel? subcategory;
  final ConceptModel? concept;
}

/// Tabla matriz bidireccional construida sobre `two_dimensional_scrollables`
/// (`TableView.builder`).
///
/// - Columna fija izquierda (`pinnedColumnCount: 1`): árbol colapsable de 4 niveles
///   (`Macro-categoría → Categoría → Subcategoría → Concepto`).
/// - Filas fijas superiores (`pinnedRowCount: 6`): encabezado de semanas y las
///   5 filas fijas de resumen (Saldo Inicial, Total Ingresos, Total Gastos,
///   Flujo Neto, Saldo Final).
class CashflowMatrixTable extends ConsumerWidget {
  const CashflowMatrixTable({super.key, required this.viewModel});

  final MatrixViewModel viewModel;

  static const String _incomeSectionKey = 'section_income';
  static const String _expenseSectionKey = 'section_expense';

  static String _macroNodeKey(String id) => 'macro_$id';
  static String _categoryNodeKey(String id) => 'cat_$id';
  static String _subcategoryNodeKey(String id) => 'sub_$id';

  static bool _isMirrorSubcategory(CategoryModel cat, List<SubcategoryGroup> subs) {
    return subs.length == 1 &&
        subs.first.subcategory.name.trim().toLowerCase() ==
            cat.name.trim().toLowerCase();
  }

  void _appendHierarchyRows(
    List<_MatrixRowSpec> rows,
    List<MacroCategoryGroup> groups,
    Set<String> collapsedNodes,
  ) {
    for (final macroGroup in groups) {
      final macro = macroGroup.macroCategory;
      rows.add(
        _MatrixRowSpec(
          kind: _MatrixRowKind.macroCategory,
          macroCategory: macro,
        ),
      );
      if (!collapsedNodes.contains(_macroNodeKey(macro.id))) {
        for (final catGroup in macroGroup.categories) {
          final cat = catGroup.category;
          rows.add(
            _MatrixRowSpec(
              kind: _MatrixRowKind.category,
              macroCategory: macro,
              category: cat,
            ),
          );
          if (!collapsedNodes.contains(_categoryNodeKey(cat.id))) {
            final isMirror = _isMirrorSubcategory(cat, catGroup.subcategories);
            for (final subGroup in catGroup.subcategories) {
              final sub = subGroup.subcategory;
              if (!isMirror) {
                rows.add(
                  _MatrixRowSpec(
                    kind: _MatrixRowKind.subcategory,
                    macroCategory: macro,
                    category: cat,
                    subcategory: sub,
                  ),
                );
              }
              if (!collapsedNodes.contains(_subcategoryNodeKey(sub.id))) {
                for (final concept in subGroup.concepts) {
                  rows.add(
                    _MatrixRowSpec(
                      kind: _MatrixRowKind.concept,
                      macroCategory: macro,
                      category: cat,
                      subcategory: sub,
                      concept: concept,
                    ),
                  );
                }
              }
            }
          }
        }
      }
    }
  }

  List<_MatrixRowSpec> _buildRowSpecs(Set<String> collapsedNodes) {
    final rows = <_MatrixRowSpec>[
      // 6 filas fijas (índices 0..5)
      const _MatrixRowSpec(kind: _MatrixRowKind.header),
      const _MatrixRowSpec(kind: _MatrixRowKind.summaryOpening),
      const _MatrixRowSpec(kind: _MatrixRowKind.summaryIncome),
      const _MatrixRowSpec(kind: _MatrixRowKind.summaryExpense),
      const _MatrixRowSpec(kind: _MatrixRowKind.summaryNetFlow),
      const _MatrixRowSpec(kind: _MatrixRowKind.summaryClosing),
    ];

    // Sección Ingresos
    rows.add(const _MatrixRowSpec(kind: _MatrixRowKind.sectionIncome));
    if (!collapsedNodes.contains(_incomeSectionKey)) {
      _appendHierarchyRows(rows, viewModel.incomeGroups, collapsedNodes);
    }

    // Sección Gastos
    rows.add(const _MatrixRowSpec(kind: _MatrixRowKind.sectionExpense));
    if (!collapsedNodes.contains(_expenseSectionKey)) {
      _appendHierarchyRows(rows, viewModel.expenseGroups, collapsedNodes);
    }

    // Sección informativa de Transferencias
    rows.add(const _MatrixRowSpec(kind: _MatrixRowKind.transfers));

    return rows;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collapsedNodes = ref.watch(collapsedNodesProvider);
    final valueMode = ref.watch(matrixValueModeProvider);
    final modeValues = viewModel.valuesFor(valueMode);
    final rows = _buildRowSpecs(collapsedNodes);
    final weeks = viewModel.weeks;
    final columnCount = 1 + weeks.length + 1;

    const borderColor = Color(0xFFE6ECF2);
    const strongBorderColor = AppTheme.borderStrong;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 720;
        final leftColumnWidth = isCompact ? 198.0 : 276.0;
        final minWeekWidth = isCompact ? 116.0 : 134.0;
        final minTotalWidth = isCompact ? 126.0 : 148.0;

        final remainingWidth = constraints.maxWidth - leftColumnWidth;
        final naturalDataWidth = weeks.length * minWeekWidth + minTotalWidth;
        final double weekColumnWidth;
        final double totalColumnWidth;

        if (remainingWidth > naturalDataWidth) {
          final extraPerCol =
              (remainingWidth - naturalDataWidth) / (weeks.length + 1);
          weekColumnWidth = minWeekWidth + extraPerCol;
          totalColumnWidth = minTotalWidth + extraPerCol;
        } else {
          weekColumnWidth = minWeekWidth;
          totalColumnWidth = minTotalWidth;
        }

        return TableView.builder(
          pinnedRowCount: 6,
          pinnedColumnCount: 1,
          columnCount: columnCount,
          rowCount: rows.length,
          columnBuilder: (int colIndex) {
            final isLeft = colIndex == 0;
            final isTotal = colIndex == columnCount - 1;
            final width = isLeft
                ? leftColumnWidth
                : (isTotal ? totalColumnWidth : weekColumnWidth);

            return TableSpan(
              extent: FixedTableSpanExtent(width),
              foregroundDecoration: TableSpanDecoration(
                border: TableSpanBorder(
                  trailing: BorderSide(
                    color: isLeft ? strongBorderColor : borderColor,
                    width: isLeft ? 1.2 : 0.8,
                  ),
                  leading: isTotal
                      ? const BorderSide(color: strongBorderColor, width: 1.0)
                      : BorderSide.none,
                ),
              ),
            );
          },
          rowBuilder: (int rowIndex) {
            final spec = rows[rowIndex];
            final height = switch (spec.kind) {
              _MatrixRowKind.header => 58.0,
              _MatrixRowKind.summaryClosing => 38.0,
              _MatrixRowKind.summaryOpening ||
              _MatrixRowKind.summaryIncome ||
              _MatrixRowKind.summaryExpense ||
              _MatrixRowKind.summaryNetFlow => 33.0,
              _MatrixRowKind.sectionIncome ||
              _MatrixRowKind.sectionExpense ||
              _MatrixRowKind.transfers => 38.0,
              _MatrixRowKind.macroCategory => 35.0,
              _MatrixRowKind.category => 34.0,
              _MatrixRowKind.subcategory => 33.0,
              _MatrixRowKind.concept => 33.0,
            };

            final isSummaryBottom = spec.kind == _MatrixRowKind.summaryClosing;
            final isHeader = spec.kind == _MatrixRowKind.header;

            return TableSpan(
              extent: FixedTableSpanExtent(height),
              foregroundDecoration: TableSpanDecoration(
                border: TableSpanBorder(
                  trailing: BorderSide(
                    color: isSummaryBottom
                        ? AppTheme.brandPrimary.withValues(alpha: 0.25)
                        : (isHeader ? AppTheme.brandPrimary : borderColor),
                    width: isSummaryBottom ? 2.0 : 0.8,
                  ),
                ),
              ),
            );
          },
          cellBuilder: (BuildContext context, TableVicinity vicinity) {
            final rowSpec = rows[vicinity.row];
            final col = vicinity.column;

            return TableViewCell(
              child: _buildCell(
                context: context,
                ref: ref,
                spec: rowSpec,
                colIndex: col,
                totalColIndex: columnCount - 1,
                collapsedNodes: collapsedNodes,
                valueMode: valueMode,
                modeValues: modeValues,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCell({
    required BuildContext context,
    required WidgetRef ref,
    required _MatrixRowSpec spec,
    required int colIndex,
    required int totalColIndex,
    required Set<String> collapsedNodes,
    required MatrixValueMode valueMode,
    required MatrixModeValues? modeValues,
  }) {
    final isDifference = valueMode == MatrixValueMode.difference;
    final theme = Theme.of(context);
    final isLeft = colIndex == 0;
    final isTotalCol = colIndex == totalColIndex;
    final week = (!isLeft && !isTotalCol) ? viewModel.weeks[colIndex - 1] : null;
    final isCurrentWeek = week != null && week.contains(viewModel.today);

    // 1. Fila de encabezados (azul petróleo oscuro ejecutivo)
    if (spec.kind == _MatrixRowKind.header) {
      if (isLeft) {
        return Container(
          color: AppTheme.brandPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          child: const Text(
            'Macro / Cat / Sub / Concepto',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: 0.15,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }

      if (isTotalCol) {
        return Container(
          color: AppTheme.brandPrimaryLight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerRight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              const Text(
                'Total Mes',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.1,
                ),
              ),
              Text(
                '${viewModel.weeks.length} sem.',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        );
      }

      final w = week!;
      return Container(
        decoration: BoxDecoration(
          color: isCurrentWeek
              ? const Color(0xFF10495E)
              : AppTheme.brandPrimary,
          border: isCurrentWeek
              ? const Border(
                  top: BorderSide(color: Color(0xFF34D399), width: 3),
                )
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        alignment: Alignment.centerRight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (isCurrentWeek) ...<Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: const BoxDecoration(
                      color: Color(0xFF34D399),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                Text(
                  'Sem ${w.weekIndexInMonth}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isCurrentWeek
                        ? const Color(0xFFA7F3D0)
                        : Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              w.formatHeaderRange(),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.78),
                fontFeatures: AppTheme.tabularNumbers,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }

    // 2. Filas fijas de resumen
    if (_isSummaryRow(spec.kind)) {
      return _buildSummaryCell(
        context: context,
        spec: spec,
        isLeft: isLeft,
        isTotalCol: isTotalCol,
        weekIndex: colIndex - 1,
        isCurrentWeek: isCurrentWeek,
      );
    }

    // 3. Secciones colapsables (Ingresos / Gastos)
    if (spec.kind == _MatrixRowKind.sectionIncome ||
        spec.kind == _MatrixRowKind.sectionExpense) {
      final isIncome = spec.kind == _MatrixRowKind.sectionIncome;
      final nodeKey = isIncome ? _incomeSectionKey : _expenseSectionKey;
      final collapsed = collapsedNodes.contains(nodeKey);
      final sectionColor = isIncome ? AppTheme.income : AppTheme.expense;
      final bg = isIncome ? const Color(0xFFF0FDF8) : const Color(0xFFFEF6F6);

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: sectionColor, width: 3.5),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: sectionColor,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      isIncome ? 'Ingresos' : 'Gastos',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: sectionColor,
                        letterSpacing: -0.1,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final mv = modeValues;
      final modeText = mv == null
          ? null
          : _modeText(
              isTotalCol
                  ? (isIncome ? mv.incomeMonth : mv.expenseMonth)
                  : (mv.includesWeek(week!.key)
                        ? ((isIncome ? mv.incomeWeek : mv.expenseWeek)[week
                                  .key] ??
                              0)
                        : null),
              isIncome: isIncome,
              isDifference: isDifference,
            );

      final int amount;
      if (isTotalCol) {
        amount = isIncome
            ? viewModel.monthTotalIncomeCents
            : viewModel.monthTotalExpenseCents;
      } else {
        final summary = viewModel.weeklySummaries[week!.key];
        amount = summary == null
            ? 0
            : (isIncome
                  ? summary.totalIncomeCents
                  : summary.totalExpenseCents);
      }

      return Container(
        color: isTotalCol ? sectionColor.withValues(alpha: 0.11) : bg,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerRight,
        child: Text(
          modeText?.text ?? Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w800,
            color:
                modeText?.color ??
                (amount == 0 ? AppTheme.textMuted : sectionColor),
            fontFeatures: AppTheme.tabularNumbers,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 4. Nivel 1: Macro-categoría
    if (spec.kind == _MatrixRowKind.macroCategory) {
      final macro = spec.macroCategory!;
      final nodeKey = _macroNodeKey(macro.id);
      final collapsed = collapsedNodes.contains(nodeKey);
      const bg = AppTheme.surfaceSubtle;
      final macroColor = Color(macro.colorValue);

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            key: ValueKey<String>('row_macro_${macro.id}'),
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: macroColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      CategoryIcons.fromCodePoint(macro.iconCodePoint),
                      size: 13,
                      color: macroColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      macro.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final amount = isTotalCol
          ? (viewModel.macroCategoryMonthTotals[macro.id] ?? 0)
          : viewModel.totalForMacroCategoryWeek(macro.id, week!.key);
      final mv = modeValues;
      final modeText = mv == null
          ? null
          : _modeText(
              _modeLookup(
                mv,
                mv.macroCategoryWeek,
                mv.macroCategoryMonth,
                macro.id,
                week,
              ),
              isIncome: macro.type == MacroCategoryType.income,
              isDifference: isDifference,
            );

      return Container(
        color: isTotalCol
            ? AppTheme.surfaceMuted
            : (isCurrentWeek
                  ? AppTheme.brandPrimary.withValues(alpha: 0.035)
                  : bg),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerRight,
        child: Text(
          modeText?.text ?? Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color:
                modeText?.color ??
                (amount == 0 ? AppTheme.textMuted : AppTheme.textPrimary),
            fontFeatures: AppTheme.tabularNumbers,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 5. Nivel 2: Categoría
    if (spec.kind == _MatrixRowKind.category) {
      final macro = spec.macroCategory!;
      final cat = spec.category!;
      final nodeKey = _categoryNodeKey(cat.id);
      final collapsed = collapsedNodes.contains(nodeKey);
      const bg = Color(0xFFF6F9FC);
      final macroColor = Color(macro.colorValue);
      final catIcon = CategoryIcons.fromCodePoint(
        cat.iconCodePoint ?? macro.iconCodePoint,
      );

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            key: ValueKey<String>('row_cat_${cat.id}'),
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.only(left: 24, right: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 17,
                    color: AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    catIcon,
                    size: 15,
                    color: macroColor.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      cat.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final amount = isTotalCol
          ? (viewModel.categoryMonthTotals[cat.id] ?? 0)
          : viewModel.totalForCategoryWeek(cat.id, week!.key);
      final mv = modeValues;
      final modeText = mv == null
          ? null
          : _modeText(
              _modeLookup(mv, mv.categoryWeek, mv.categoryMonth, cat.id, week),
              isIncome: macro.type == MacroCategoryType.income,
              isDifference: isDifference,
            );

      return Container(
        color: isTotalCol
            ? const Color(0xFFEDF2F7)
            : (isCurrentWeek
                  ? AppTheme.brandPrimary.withValues(alpha: 0.03)
                  : bg),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerRight,
        child: Text(
          modeText?.text ?? Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color:
                modeText?.color ??
                (amount == 0 ? AppTheme.textMuted : AppTheme.textPrimary),
            fontFeatures: AppTheme.tabularNumbers,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 6. Nivel 3: Subcategoría
    if (spec.kind == _MatrixRowKind.subcategory) {
      final macro = spec.macroCategory!;
      final sub = spec.subcategory!;
      final nodeKey = _subcategoryNodeKey(sub.id);
      final collapsed = collapsedNodes.contains(nodeKey);
      const bg = Color(0xFFFCFDFE);
      final subIcon = CategoryIcons.fromCodePoint(
        sub.iconCodePoint ?? spec.category?.iconCodePoint ?? macro.iconCodePoint,
      );

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            key: ValueKey<String>('row_sub_${sub.id}'),
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.only(left: 38, right: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 15,
                    color: AppTheme.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    subIcon,
                    size: 13.5,
                    color: Color(macro.colorValue).withValues(alpha: 0.78),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      sub.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final amount = isTotalCol
          ? (viewModel.subcategoryMonthTotals[sub.id] ?? 0)
          : viewModel.totalForSubcategoryWeek(sub.id, week!.key);
      final mv = modeValues;
      final modeText = mv == null
          ? null
          : _modeText(
              _modeLookup(
                mv,
                mv.subcategoryWeek,
                mv.subcategoryMonth,
                sub.id,
                week,
              ),
              isIncome: macro.type == MacroCategoryType.income,
              isDifference: isDifference,
            );

      return Container(
        color: isTotalCol
            ? AppTheme.surfaceSubtle
            : (isCurrentWeek
                  ? AppTheme.brandPrimary.withValues(alpha: 0.025)
                  : bg),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerRight,
        child: Text(
          modeText?.text ?? Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color:
                modeText?.color ??
                (amount == 0 ? AppTheme.textMuted : AppTheme.textSecondary),
            fontFeatures: AppTheme.tabularNumbers,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 7. Nivel 4: Concepto (celdas interactivas)
    if (spec.kind == _MatrixRowKind.concept) {
      final macro = spec.macroCategory!;
      final cat = spec.category;
      final sub = spec.subcategory!;
      final concept = spec.concept!;
      final mv = modeValues;
      // Los avisos de presupuesto y de proyectados solo aplican a la proyección.
      final overMonthlyBudget =
          mv == null && viewModel.isConceptOverMonthlyBudget(concept);
      final modeText = mv == null
          ? null
          : _modeText(
              _modeLookup(
                mv,
                mv.conceptWeek,
                mv.conceptMonth,
                concept.id,
                week,
              ),
              isIncome: macro.type == MacroCategoryType.income,
              isDifference: isDifference,
            );

      if (isLeft) {
        return Container(
          color: overMonthlyBudget ? AppTheme.warningSoft : AppTheme.surfaceCard,
          padding: const EdgeInsets.only(left: 54, right: 8),
          alignment: Alignment.centerLeft,
          child: Row(
            children: <Widget>[
              Container(
                width: 4,
                height: 4,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: Color(macro.colorValue).withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Text(
                  concept.isArchived
                      ? '${concept.name} (Archivado)'
                      : concept.name,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: concept.isArchived
                        ? AppTheme.textMuted
                        : AppTheme.textPrimary,
                    fontStyle: concept.isArchived
                        ? FontStyle.italic
                        : FontStyle.normal,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (overMonthlyBudget)
                const Tooltip(
                  message: 'Supera el presupuesto mensual',
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 15,
                    color: AppTheme.warning,
                  ),
                ),
            ],
          ),
        );
      }

      if (isTotalCol) {
        final total = viewModel.conceptMonthTotals[concept.id] ?? 0;
        return Container(
          color: overMonthlyBudget
              ? const Color(0xFFFEF3C7)
              : AppTheme.surfaceSubtle,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerRight,
          child: Text(
            modeText?.text ?? Money.format(total, emptyIfZero: true),
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: AppTheme.tabularNumbers,
              color:
                  modeText?.color ??
                  (overMonthlyBudget
                      ? const Color(0xFFB45309)
                      : (total == 0
                            ? AppTheme.textMuted
                            : AppTheme.textPrimary)),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }

      final w = week!;
      final cellData = viewModel.cellForConcept(concept.id, w.key);
      final overWeeklyBudget =
          mv == null && viewModel.isConceptOverWeeklyBudget(concept, w.key);
      final showProjectionMarks = mv == null;
      final isBeforeStart = viewModel.isWeekBeforeStart(w);

      final Color bgColor;
      if (isBeforeStart) {
        bgColor = AppTheme.surfaceMuted.withValues(alpha: 0.55);
      } else if (overWeeklyBudget) {
        bgColor = const Color(0xFFFEF3C7);
      } else if (isCurrentWeek) {
        bgColor = AppTheme.brandPrimary.withValues(alpha: 0.03);
      } else {
        bgColor = AppTheme.surfaceCard;
      }

      return Material(
        color: bgColor,
        child: InkWell(
          key: ValueKey<String>('cell_${concept.id}_${w.key}'),
          hoverColor: AppTheme.brandPrimary.withValues(alpha: 0.06),
          onTap: () => showCellDetailModal(
            context: context,
            week: w,
            macroCategory: macro,
            category: cat,
            subcategory: sub,
            concept: concept,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (showProjectionMarks && cellData.hasOverdueProjected)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Tooltip(
                      message: 'Contiene proyectados vencidos',
                      child: Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: AppTheme.warning,
                      ),
                    ),
                  )
                else if (showProjectionMarks &&
                    cellData.hasProjected &&
                    cellData.totalCents > 0)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.brandAccent.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                  ),
                Flexible(
                  child: Text(
                    isBeforeStart
                        ? '·'
                        : (modeText?.text ??
                              Money.format(
                                cellData.totalCents,
                                emptyIfZero: true,
                              )),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontStyle: showProjectionMarks && cellData.hasProjected
                          ? FontStyle.italic
                          : FontStyle.normal,
                      fontWeight: cellData.totalCents > 0
                          ? FontWeight.w500
                          : FontWeight.w400,
                      fontFeatures: AppTheme.tabularNumbers,
                      color:
                          modeText?.color ??
                          (overWeeklyBudget
                              ? const Color(0xFFB45309)
                              : (cellData.totalCents == 0
                                    ? AppTheme.textMuted.withValues(alpha: 0.65)
                                    : AppTheme.textPrimary)),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 7. Sección informativa de Transferencias
    const transferBg = Color(0xFFF5F7FF);
    if (isLeft) {
      return Container(
        decoration: const BoxDecoration(
          color: transferBg,
          border: Border(
            left: BorderSide(color: AppTheme.transfer, width: 3.5),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.swap_horiz_rounded,
              size: 18,
              color: AppTheme.transfer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Transferencias',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.transfer,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    if (isTotalCol) {
      return Container(
        color: AppTheme.transferSoft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerRight,
        child: Text(
          Money.format(viewModel.monthTotalTransferCents, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppTheme.transfer,
            fontFeatures: AppTheme.tabularNumbers,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    final w = week!;
    final transferCell = viewModel.cellForTransfers(w.key);
    final isBeforeStart = viewModel.isWeekBeforeStart(w);
    return Material(
      color: isBeforeStart
          ? AppTheme.surfaceMuted.withValues(alpha: 0.55)
          : transferBg,
      child: InkWell(
        key: ValueKey<String>('cell_transfers_${w.key}'),
        hoverColor: AppTheme.transfer.withValues(alpha: 0.08),
        onTap: () => showCellDetailModal(
          context: context,
          week: w,
          isTransfers: true,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              if (!isBeforeStart && transferCell.hasOverdueProjected)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: 'Contiene transferencias proyectadas vencidas',
                    child: Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: AppTheme.warning,
                    ),
                  ),
                ),
              Flexible(
                child: Text(
                  isBeforeStart
                      ? '·'
                      : Money.format(
                          transferCell.totalCents,
                          emptyIfZero: true,
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontStyle: transferCell.hasProjected
                        ? FontStyle.italic
                        : FontStyle.normal,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabularNumbers,
                    color: isBeforeStart || transferCell.totalCents == 0
                        ? AppTheme.textMuted
                        : AppTheme.transfer,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Valor de un nodo en un modo distinto de Proyectado: el total del mes en
  /// la columna Total Mes ([week] null), o null si el tramo no tiene valor en
  /// ese modo (en Diferencia, semanas que todavía no empiezan).
  static int? _modeLookup(
    MatrixModeValues values,
    Map<String, Map<String, int>> weekMap,
    Map<String, int> monthMap,
    String id,
    WeekRange? week,
  ) {
    if (week == null) return monthMap[id] ?? 0;
    if (!values.includesWeek(week.key)) return null;
    return weekMap[id]?[week.key] ?? 0;
  }

  /// Texto y color de un monto en los modos Plan / Real / Diferencia. Color
  /// null = el habitual de la fila. En Diferencia, verde si favorece al flujo
  /// (más ingreso o menos gasto que lo planeado) y rojo si lo perjudica.
  static ({String text, Color? color}) _modeText(
    int? cents, {
    required bool isIncome,
    required bool isDifference,
  }) {
    if (cents == null) return (text: '·', color: AppTheme.textMuted);
    if (!isDifference || cents == 0) {
      return (
        text: Money.format(cents, emptyIfZero: true),
        color: cents == 0 ? AppTheme.textMuted : null,
      );
    }
    final favorable = isIncome ? cents > 0 : cents < 0;
    return (
      text: Money.format(cents, showPlusSign: true),
      color: favorable ? AppTheme.income : AppTheme.expense,
    );
  }

  bool _isSummaryRow(_MatrixRowKind kind) {
    return kind == _MatrixRowKind.summaryOpening ||
        kind == _MatrixRowKind.summaryIncome ||
        kind == _MatrixRowKind.summaryExpense ||
        kind == _MatrixRowKind.summaryNetFlow ||
        kind == _MatrixRowKind.summaryClosing;
  }

  Widget _buildSummaryCell({
    required BuildContext context,
    required _MatrixRowSpec spec,
    required bool isLeft,
    required bool isTotalCol,
    required int weekIndex,
    required bool isCurrentWeek,
  }) {
    final theme = Theme.of(context);
    final isClosing = spec.kind == _MatrixRowKind.summaryClosing;
    final threshold = viewModel.settings.lowBalanceThresholdCents;

    final String label = switch (spec.kind) {
      _MatrixRowKind.summaryOpening => 'Saldo Inicial',
      _MatrixRowKind.summaryIncome => 'Total Ingresos',
      _MatrixRowKind.summaryExpense => 'Total Gastos',
      _MatrixRowKind.summaryNetFlow => 'Flujo Neto',
      _MatrixRowKind.summaryClosing => 'Saldo Final',
      _ => '',
    };

    if (isLeft) {
      return Container(
        color: isClosing ? const Color(0xFFEAF0F5) : AppTheme.surfaceCard,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: isClosing ? FontWeight.w800 : FontWeight.w600,
            color: isClosing ? AppTheme.brandPrimary : AppTheme.textSecondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    int? valueCents;
    if (isTotalCol) {
      if (viewModel.hasValidWeeksInMonth) {
        valueCents = switch (spec.kind) {
          _MatrixRowKind.summaryOpening => viewModel.monthOpeningBalanceCents,
          _MatrixRowKind.summaryIncome => viewModel.monthTotalIncomeCents,
          _MatrixRowKind.summaryExpense => viewModel.monthTotalExpenseCents,
          _MatrixRowKind.summaryNetFlow => viewModel.monthNetFlowCents,
          _MatrixRowKind.summaryClosing => viewModel.monthClosingBalanceCents,
          _ => null,
        };
      }
    } else {
      final week = viewModel.weeks[math.max(0, weekIndex)];
      final summary = viewModel.weeklySummaries[week.key];
      if (summary != null) {
        valueCents = switch (spec.kind) {
          _MatrixRowKind.summaryOpening => summary.openingBalanceCents,
          _MatrixRowKind.summaryIncome => summary.totalIncomeCents,
          _MatrixRowKind.summaryExpense => summary.totalExpenseCents,
          _MatrixRowKind.summaryNetFlow => summary.netFlowCents,
          _MatrixRowKind.summaryClosing => summary.closingBalanceCents,
          _ => null,
        };
      }
    }

    final isLowBalanceAlert =
        isClosing && valueCents != null && valueCents < threshold;

    Color bgColor;
    if (isLowBalanceAlert) {
      bgColor = AppTheme.expenseSoft;
    } else if (isClosing) {
      bgColor = isTotalCol
          ? const Color(0xFFDCEBF3)
          : const Color(0xFFEAF0F5);
    } else if (isTotalCol) {
      bgColor = AppTheme.surfaceSubtle;
    } else if (isCurrentWeek) {
      bgColor = AppTheme.brandPrimary.withValues(alpha: 0.035);
    } else {
      bgColor = AppTheme.surfaceCard;
    }

    Color textColor = AppTheme.textPrimary;
    if (valueCents == null) {
      textColor = AppTheme.textMuted;
    } else if (isLowBalanceAlert) {
      textColor = AppTheme.expense;
    } else {
      switch (spec.kind) {
        case _MatrixRowKind.summaryIncome:
          textColor = valueCents > 0 ? AppTheme.income : AppTheme.textMuted;
        case _MatrixRowKind.summaryExpense:
          textColor = valueCents > 0 ? AppTheme.expense : AppTheme.textMuted;
        case _MatrixRowKind.summaryNetFlow:
          textColor = valueCents > 0
              ? AppTheme.income
              : (valueCents < 0 ? AppTheme.expense : AppTheme.textSecondary);
        case _MatrixRowKind.summaryClosing:
          textColor = AppTheme.brandPrimary;
        default:
          textColor = AppTheme.textSecondary;
      }
    }

    final formattedText = valueCents == null
        ? '—'
        : Money.format(
            valueCents,
            showPlusSign: spec.kind == _MatrixRowKind.summaryNetFlow,
          );

    return Container(
      color: bgColor,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          if (isLowBalanceAlert) ...<Widget>[
            const Tooltip(
              message: 'Saldo Final por debajo del umbral mínimo',
              child: Icon(
                Icons.warning_rounded,
                size: 15,
                color: AppTheme.expense,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              formattedText,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: isClosing ? FontWeight.w800 : FontWeight.w600,
                color: textColor,
                fontFeatures: AppTheme.tabularNumbers,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
