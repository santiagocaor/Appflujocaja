import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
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
  subcategory,
  concept,
  transfers,
}

class _MatrixRowSpec {
  const _MatrixRowSpec({
    required this.kind,
    this.macroCategory,
    this.subcategory,
    this.concept,
  });

  final _MatrixRowKind kind;
  final MacroCategoryModel? macroCategory;
  final SubcategoryModel? subcategory;
  final ConceptModel? concept;
}

/// Tabla matriz bidireccional construida sobre `two_dimensional_scrollables`
/// (`TableView.builder`).
///
/// - Columna fija izquierda (`pinnedColumnCount: 1`): árbol colapsable de 3 niveles
///   (`Macro-categoría → Subcategoría → Concepto`).
/// - Filas fijas superiores (`pinnedRowCount: 6`): encabezado de semanas y las
///   5 filas fijas de resumen (Saldo Inicial, Total Ingresos, Total Gastos,
///   Flujo Neto, Saldo Final).
class CashflowMatrixTable extends ConsumerWidget {
  const CashflowMatrixTable({super.key, required this.viewModel});

  final MatrixViewModel viewModel;

  static const String _incomeSectionKey = 'section_income';
  static const String _expenseSectionKey = 'section_expense';

  static String _macroNodeKey(String id) => 'macro_$id';
  static String _subcategoryNodeKey(String id) => 'sub_$id';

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
        for (final subGroup in macroGroup.subcategories) {
          final sub = subGroup.subcategory;
          rows.add(
            _MatrixRowSpec(
              kind: _MatrixRowKind.subcategory,
              macroCategory: macro,
              subcategory: sub,
            ),
          );
          if (!collapsedNodes.contains(_subcategoryNodeKey(sub.id))) {
            for (final concept in subGroup.concepts) {
              rows.add(
                _MatrixRowSpec(
                  kind: _MatrixRowKind.concept,
                  macroCategory: macro,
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
    final rows = _buildRowSpecs(collapsedNodes);
    final weeks = viewModel.weeks;
    final columnCount = 1 + weeks.length + 1; // Jerarquía + semanas + Total Mes

    final theme = Theme.of(context);
    final borderColor = theme.colorScheme.outlineVariant.withValues(alpha: 0.7);
    final strongBorderColor = theme.colorScheme.outline.withValues(alpha: 0.55);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 720;
        final leftColumnWidth = isCompact ? 188.0 : 254.0;
        final minWeekWidth = isCompact ? 116.0 : 132.0;
        final minTotalWidth = isCompact ? 124.0 : 144.0;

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
                    width: isLeft ? 1.2 : 0.7,
                  ),
                  leading: isTotal
                      ? BorderSide(color: strongBorderColor, width: 1.0)
                      : BorderSide.none,
                ),
              ),
            );
          },
          rowBuilder: (int rowIndex) {
            final spec = rows[rowIndex];
            final height = switch (spec.kind) {
              _MatrixRowKind.header => 60.0,
              _MatrixRowKind.summaryClosing => 40.0,
              _MatrixRowKind.summaryOpening ||
              _MatrixRowKind.summaryIncome ||
              _MatrixRowKind.summaryExpense ||
              _MatrixRowKind.summaryNetFlow => 34.0,
              _MatrixRowKind.sectionIncome ||
              _MatrixRowKind.sectionExpense ||
              _MatrixRowKind.transfers => 40.0,
              _MatrixRowKind.macroCategory => 38.0,
              _MatrixRowKind.subcategory => 36.0,
              _MatrixRowKind.concept => 36.0,
            };

            final isSummaryBottom = spec.kind == _MatrixRowKind.summaryClosing;
            final isHeader = spec.kind == _MatrixRowKind.header;

            return TableSpan(
              extent: FixedTableSpanExtent(height),
              foregroundDecoration: TableSpanDecoration(
                border: TableSpanBorder(
                  trailing: BorderSide(
                    color: (isSummaryBottom || isHeader)
                        ? strongBorderColor
                        : borderColor,
                    width: isSummaryBottom ? 1.8 : (isHeader ? 1.2 : 0.7),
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
  }) {
    final theme = Theme.of(context);
    final isLeft = colIndex == 0;
    final isTotalCol = colIndex == totalColIndex;
    final week = (!isLeft && !isTotalCol) ? viewModel.weeks[colIndex - 1] : null;
    final isCurrentWeek = week != null && week.contains(viewModel.today);

    // 1. Fila de encabezados
    if (spec.kind == _MatrixRowKind.header) {
      if (isLeft) {
        return Container(
          color: theme.colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          child: Text(
            'Macro / Sub / Concepto',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }

      if (isTotalCol) {
        return Container(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.65),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.centerRight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                'Total Mes',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              Text(
                '${viewModel.weeks.length} sem.',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer.withValues(
                    alpha: 0.8,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      final w = week!;
      return Container(
        color: isCurrentWeek
            ? theme.colorScheme.primary.withValues(alpha: 0.14)
            : theme.colorScheme.surfaceContainerHighest,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                Text(
                  'Sem ${w.weekIndexInMonth}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isCurrentWeek
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              w.formatHeaderRange(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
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
      final sectionColor = isIncome
          ? const Color(0xFF1B8A5A)
          : const Color(0xFFC62828);
      final bg = sectionColor.withValues(alpha: 0.08);

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right
                        : Icons.keyboard_arrow_down,
                    size: 20,
                    color: sectionColor,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      isIncome ? 'Ingresos' : 'Gastos',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: sectionColor,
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
        color: isTotalCol ? sectionColor.withValues(alpha: 0.13) : bg,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerRight,
        child: Text(
          Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: amount == 0 ? theme.colorScheme.outline : sectionColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 4. Nivel 1: Fila de Macro-categoría (colapsable, subtotal de subcategorías)
    if (spec.kind == _MatrixRowKind.macroCategory) {
      final macro = spec.macroCategory!;
      final nodeKey = _macroNodeKey(macro.id);
      final collapsed = collapsedNodes.contains(nodeKey);
      final bg = theme.colorScheme.surfaceContainerLow;

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            key: ValueKey<String>('row_macro_${macro.id}'),
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right
                        : Icons.keyboard_arrow_down,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    CategoryIcons.fromCodePoint(macro.iconCodePoint),
                    size: 16,
                    color: Color(macro.colorValue),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      macro.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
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

      return Container(
        color: isTotalCol
            ? theme.colorScheme.surfaceContainer
            : (isCurrentWeek
                  ? theme.colorScheme.primary.withValues(alpha: 0.04)
                  : bg),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerRight,
        child: Text(
          Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: amount == 0
                ? theme.colorScheme.outline
                : theme.colorScheme.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 5. Nivel 2: Fila de Subcategoría (colapsable, subtotal de conceptos)
    if (spec.kind == _MatrixRowKind.subcategory) {
      final macro = spec.macroCategory!;
      final sub = spec.subcategory!;
      final nodeKey = _subcategoryNodeKey(sub.id);
      final collapsed = collapsedNodes.contains(nodeKey);
      final bg = theme.colorScheme.surfaceContainerLowest;
      final subIcon = CategoryIcons.fromCodePoint(
        sub.iconCodePoint ?? macro.iconCodePoint,
      );

      if (isLeft) {
        return Material(
          color: bg,
          child: InkWell(
            key: ValueKey<String>('row_sub_${sub.id}'),
            onTap: () =>
                ref.read(collapsedNodesProvider.notifier).toggle(nodeKey),
            child: Padding(
              padding: const EdgeInsets.only(left: 30, right: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_right
                        : Icons.keyboard_arrow_down,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    subIcon,
                    size: 14,
                    color: Color(macro.colorValue).withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      sub.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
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

      return Container(
        color: isTotalCol
            ? theme.colorScheme.surfaceContainerLow
            : (isCurrentWeek
                  ? theme.colorScheme.primary.withValues(alpha: 0.03)
                  : bg),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerRight,
        child: Text(
          Money.format(amount, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: amount == 0
                ? theme.colorScheme.outline
                : theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    // 6. Nivel 3: Fila de Concepto (hoja interactiva que abre el modal de celda)
    if (spec.kind == _MatrixRowKind.concept) {
      final macro = spec.macroCategory!;
      final sub = spec.subcategory!;
      final concept = spec.concept!;
      final overMonthlyBudget = viewModel.isConceptOverMonthlyBudget(concept);

      if (isLeft) {
        return Container(
          color: overMonthlyBudget
              ? const Color(0xFFFFF8E1)
              : theme.colorScheme.surface,
          padding: const EdgeInsets.only(left: 52, right: 8),
          alignment: Alignment.centerLeft,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  concept.name,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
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
                    color: Color(0xFFEF6C00),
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
              ? const Color(0xFFFFF3CD)
              : theme.colorScheme.surfaceContainerLowest,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.centerRight,
          child: Text(
            Money.format(total, emptyIfZero: true),
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: overMonthlyBudget
                  ? const Color(0xFFB26A00)
                  : (total == 0
                        ? theme.colorScheme.outline
                        : theme.colorScheme.onSurface),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }

      final w = week!;
      final cellData = viewModel.cellForConcept(concept.id, w.key);
      final overWeeklyBudget = viewModel.isConceptOverWeeklyBudget(
        concept,
        w.key,
      );
      final isBeforeStart = viewModel.isWeekBeforeStart(w);

      final Color bgColor;
      if (isBeforeStart) {
        bgColor = theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        );
      } else if (overWeeklyBudget) {
        bgColor = const Color(0xFFFFF3CD);
      } else if (isCurrentWeek) {
        bgColor = theme.colorScheme.primary.withValues(alpha: 0.04);
      } else {
        bgColor = theme.colorScheme.surface;
      }

      return Material(
        color: bgColor,
        child: InkWell(
          key: ValueKey<String>('cell_${concept.id}_${w.key}'),
          onTap: () => showCellDetailModal(
            context: context,
            week: w,
            macroCategory: macro,
            subcategory: sub,
            concept: concept,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (cellData.hasOverdueProjected)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Tooltip(
                      message: 'Contiene proyectados vencidos',
                      child: Icon(
                        Icons.schedule,
                        size: 13,
                        color: Color(0xFFE65100),
                      ),
                    ),
                  )
                else if (cellData.hasProjected && cellData.totalCents > 0)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                  ),
                Flexible(
                  child: Text(
                    isBeforeStart
                        ? '·'
                        : Money.format(cellData.totalCents, emptyIfZero: true),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontStyle: cellData.hasProjected
                          ? FontStyle.italic
                          : FontStyle.normal,
                      fontWeight: cellData.totalCents > 0
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: overWeeklyBudget
                          ? const Color(0xFFB26A00)
                          : (cellData.totalCents == 0
                                ? theme.colorScheme.outline.withValues(
                                    alpha: 0.7,
                                  )
                                : theme.colorScheme.onSurface),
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

    // 7. Sección informativa de Transferencias (al final)
    final transferBg = theme.colorScheme.secondaryContainer.withValues(
      alpha: 0.35,
    );
    if (isLeft) {
      return Container(
        color: transferBg,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        child: Row(
          children: <Widget>[
            Icon(
              Icons.swap_horiz,
              size: 18,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Transferencias',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.secondary,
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
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.55),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerRight,
        child: Text(
          Money.format(viewModel.monthTotalTransferCents, emptyIfZero: true),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.secondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    final w = week!;
    final transferCell = viewModel.cellForTransfers(w.key);
    return Material(
      color: transferBg,
      child: InkWell(
        key: ValueKey<String>('cell_transfers_${w.key}'),
        onTap: () => showCellDetailModal(
          context: context,
          week: w,
          isTransfers: true,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              Money.format(transferCell.totalCents, emptyIfZero: true),
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: transferCell.hasProjected
                    ? FontStyle.italic
                    : FontStyle.normal,
                fontWeight: FontWeight.w600,
                color: transferCell.totalCents == 0
                    ? theme.colorScheme.outline
                    : theme.colorScheme.secondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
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
        color: isClosing
            ? theme.colorScheme.surfaceContainerHigh
            : theme.colorScheme.surfaceContainerLowest,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: isClosing ? FontWeight.w800 : FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    int? valueCents;
    if (isTotalCol) {
      valueCents = switch (spec.kind) {
        _MatrixRowKind.summaryOpening => viewModel.monthOpeningBalanceCents,
        _MatrixRowKind.summaryIncome => viewModel.monthTotalIncomeCents,
        _MatrixRowKind.summaryExpense => viewModel.monthTotalExpenseCents,
        _MatrixRowKind.summaryNetFlow => viewModel.monthNetFlowCents,
        _MatrixRowKind.summaryClosing => viewModel.monthClosingBalanceCents,
        _ => null,
      };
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
      bgColor = const Color(0xFFFDECEC);
    } else if (isClosing) {
      bgColor = isTotalCol
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
          : theme.colorScheme.surfaceContainerHigh;
    } else if (isTotalCol) {
      bgColor = theme.colorScheme.primaryContainer.withValues(alpha: 0.18);
    } else if (isCurrentWeek) {
      bgColor = theme.colorScheme.primary.withValues(alpha: 0.05);
    } else {
      bgColor = theme.colorScheme.surfaceContainerLowest;
    }

    Color textColor = theme.colorScheme.onSurface;
    if (valueCents == null) {
      textColor = theme.colorScheme.outline;
    } else if (isLowBalanceAlert) {
      textColor = const Color(0xFFB71C1C);
    } else {
      switch (spec.kind) {
        case _MatrixRowKind.summaryIncome:
          textColor = valueCents > 0
              ? const Color(0xFF1B8A5A)
              : theme.colorScheme.outline;
        case _MatrixRowKind.summaryExpense:
          textColor = valueCents > 0
              ? const Color(0xFFC62828)
              : theme.colorScheme.outline;
        case _MatrixRowKind.summaryNetFlow:
          textColor = valueCents > 0
              ? const Color(0xFF1B8A5A)
              : (valueCents < 0
                    ? const Color(0xFFC62828)
                    : theme.colorScheme.onSurfaceVariant);
        case _MatrixRowKind.summaryClosing:
          textColor = theme.colorScheme.onSurface;
        default:
          textColor = theme.colorScheme.onSurfaceVariant;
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
      padding: const EdgeInsets.symmetric(horizontal: 10),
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
                color: Color(0xFFB71C1C),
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
