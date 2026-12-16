import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../models/category_model.dart';
import '../../models/concept_model.dart';
import '../../models/macro_category_model.dart';
import '../../models/subcategory_model.dart';
import '../../models/transaction_model.dart';
import '../../providers/cashflow_providers.dart';
import 'quick_transaction_form.dart';

enum _RecurrenceActionScope { single, thisAndFollowing, all }

/// Muestra el detalle de una celda (Concepto + Semana o Transferencias + Semana)
/// con acciones en vivo: marcar como Realizado, editar, eliminar y "+ Agregar aquí".
///
/// Usa `BottomSheet` en móvil (`< 720px`) y `Dialog` en web/escritorio (`>= 720px`).
Future<void> showCellDetailModal({
  required BuildContext context,
  required WeekRange week,
  MacroCategoryModel? macroCategory,
  CategoryModel? category,
  SubcategoryModel? subcategory,
  ConceptModel? concept,
  bool isTransfers = false,
}) async {
  final isWide = MediaQuery.sizeOf(context).width >= 720;
  final content = CellDetailModalContent(
    week: week,
    macroCategory: macroCategory,
    category: category,
    subcategory: subcategory,
    concept: concept,
    isTransfers: isTransfers,
  );

  final MatrixViewModel? viewModelToAdd;
  if (isWide) {
    viewModelToAdd = await showDialog<MatrixViewModel>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
          child: content,
        ),
      ),
    );
  } else {
    viewModelToAdd = await showModalBottomSheet<MatrixViewModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        child: content,
      ),
    );
  }

  if (viewModelToAdd != null && context.mounted) {
    final defaultDate = WeekCalculator.defaultDateForWeek(
      week,
      referenceToday: viewModelToAdd.today,
    );
    await showQuickTransactionForm(
      context: context,
      viewModel: viewModelToAdd,
      initialDate: defaultDate,
      initialConceptId: concept?.id,
      initialTransferMode: isTransfers,
    );
  }
}

class CellDetailModalContent extends ConsumerWidget {
  const CellDetailModalContent({
    super.key,
    required this.week,
    this.macroCategory,
    this.category,
    this.subcategory,
    this.concept,
    this.isTransfers = false,
  });

  final WeekRange week;
  final MacroCategoryModel? macroCategory;
  final CategoryModel? category;
  final SubcategoryModel? subcategory;
  final ConceptModel? concept;
  final bool isTransfers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vmAsync = ref.watch(matrixViewModelProvider);
    final viewModel = vmAsync.valueOrNull;
    if (viewModel == null) {
      return const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final theme = Theme.of(context);
    final isBeforeStart = viewModel.isWeekBeforeStart(week);
    final isConceptArchived =
        !isTransfers &&
        ((concept?.isArchived ?? false) ||
            (subcategory?.isArchived ?? false) ||
            (category?.isArchived ?? false) ||
            (macroCategory?.isArchived ?? false));
    final cellData = isTransfers
        ? viewModel.cellForTransfers(week.key)
        : (concept != null
              ? viewModel.cellForConcept(concept!.id, week.key)
              : MatrixCellData.empty);

    final Color accentColor = isTransfers
        ? theme.colorScheme.secondary
        : (macroCategory != null
              ? Color(macroCategory!.colorValue)
              : theme.colorScheme.primary);

    final IconData headerIcon = isTransfers
        ? Icons.swap_horiz
        : CategoryIcons.fromCodePoint(
            subcategory?.iconCodePoint ??
                category?.iconCodePoint ??
                macroCategory?.iconCodePoint ??
                Icons.receipt_long_outlined.codePoint,
          );

    final String title = isTransfers
        ? 'Transferencias'
        : (concept?.name ?? 'Movimientos');
    final hierarchySegments = <String>[
      if (macroCategory != null) macroCategory!.name,
      if (category != null) category!.name,
      if (subcategory != null &&
          (category == null ||
              subcategory!.name.trim().toLowerCase() !=
                  category!.name.trim().toLowerCase()))
        subcategory!.name,
    ];
    final String subtitle = isTransfers
        ? 'Sem ${week.weekIndexInMonth} · ${week.formatHeaderRange()}'
        : '${hierarchySegments.join(' › ')} · '
              'Sem ${week.weekIndexInMonth} (${week.formatHeaderRange()})';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Encabezado
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                backgroundColor: accentColor.withValues(alpha: 0.14),
                foregroundColor: accentColor,
                child: Icon(headerIcon, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    Money.format(cellData.totalCents),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: accentColor,
                      fontFeatures: AppTheme.tabularNumbers,
                    ),
                  ),
                  Text(
                    '${cellData.transactions.length} mov.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
                tooltip: 'Cerrar',
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // Lista de movimientos
        Flexible(
          child: cellData.transactions.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.inbox_outlined,
                        size: 40,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Sin movimientos en esta semana',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: cellData.transactions.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final tx = cellData.transactions[index];
                    return _TransactionTile(
                      transaction: tx,
                      viewModel: viewModel,
                      onToggleStatus: () => ref
                          .read(cashFlowDataProvider.notifier)
                          .toggleTransactionStatus(tx),
                      onEdit: () => _handleEdit(context, viewModel, tx),
                      onDelete: () => _handleDelete(context, ref, viewModel, tx),
                    );
                  },
                ),
        ),

        const Divider(height: 1),

        // Pie con acción "+ Agregar aquí"
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            children: <Widget>[
              if (isBeforeStart)
                Expanded(
                  child: Text(
                    'Semana anterior a la fecha de inicio (${WeekCalculator.formatShortDate(viewModel.settings.startDate)}).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                )
              else if (isConceptArchived)
                Expanded(
                  child: Text(
                    'Concepto archivado: solo lectura. Puedes editar o eliminar los movimientos existentes arriba.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(viewModel),
                    icon: const Icon(Icons.add),
                    label: const Text('Agregar aquí'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handleEdit(
    BuildContext context,
    MatrixViewModel viewModel,
    TransactionModel tx,
  ) async {
    if (!tx.isRecurringInstance) {
      await showQuickTransactionForm(
        context: context,
        viewModel: viewModel,
        editRequest: TransactionEditRequest(
          kind: TransactionEditKind.standalone,
          transaction: tx,
        ),
      );
      return;
    }

    final rule = viewModel.recurringRulesById[tx.recurringRuleId];
    if (rule == null) return;

    final scope = await showDialog<_RecurrenceActionScope>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar movimiento recurrente'),
        content: const Text('¿Cómo deseas aplicar los cambios?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            key: const ValueKey<String>('edit_scope_single'),
            onPressed: () =>
                Navigator.of(ctx).pop(_RecurrenceActionScope.single),
            child: const Text('Solo esta'),
          ),
          FilledButton(
            key: const ValueKey<String>('edit_scope_following'),
            onPressed: () =>
                Navigator.of(ctx).pop(_RecurrenceActionScope.thisAndFollowing),
            child: const Text('Esta y las siguientes'),
          ),
        ],
      ),
    );

    if (scope == null || !context.mounted) return;

    await showQuickTransactionForm(
      context: context,
      viewModel: viewModel,
      editRequest: TransactionEditRequest(
        kind: scope == _RecurrenceActionScope.single
            ? TransactionEditKind.singleOccurrence
            : TransactionEditKind.thisAndFollowing,
        transaction: tx,
        recurringRule: rule,
      ),
    );
  }

  Future<void> _handleDelete(
    BuildContext context,
    WidgetRef ref,
    MatrixViewModel viewModel,
    TransactionModel tx,
  ) async {
    final notifier = ref.read(cashFlowDataProvider.notifier);

    if (!tx.isRecurringInstance) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Eliminar movimiento'),
          content: Text(
            '¿Eliminar "${tx.description}" por ${Money.format(tx.amountCents)}?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey<String>('confirm_delete_tx'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await notifier.deleteTransaction(tx.id);
      }
      return;
    }

    final rule = viewModel.recurringRulesById[tx.recurringRuleId];
    if (rule == null) return;

    final scope = await showDialog<_RecurrenceActionScope>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar movimiento recurrente'),
        content: Text(
          '¿Qué ocurrencias de "${tx.description}" deseas eliminar?',
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            key: const ValueKey<String>('delete_scope_single'),
            onPressed: () =>
                Navigator.of(ctx).pop(_RecurrenceActionScope.single),
            child: const Text('Solo esta'),
          ),
          OutlinedButton(
            key: const ValueKey<String>('delete_scope_following'),
            onPressed: () =>
                Navigator.of(ctx).pop(_RecurrenceActionScope.thisAndFollowing),
            child: const Text('Esta y las siguientes'),
          ),
          FilledButton(
            key: const ValueKey<String>('delete_scope_all'),
            onPressed: () => Navigator.of(ctx).pop(_RecurrenceActionScope.all),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Toda la serie'),
          ),
        ],
      ),
    );

    if (scope == null) return;

    switch (scope) {
      case _RecurrenceActionScope.single:
        await notifier.deleteSingleOccurrence(tx);
      case _RecurrenceActionScope.thisAndFollowing:
        await notifier.deleteRecurringThisAndFollowing(
          originalRule: rule,
          occurrenceOriginalDate: tx.originalOccurrenceDate ?? tx.date,
        );
      case _RecurrenceActionScope.all:
        await notifier.deleteEntireRecurringRule(rule.id);
    }
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.viewModel,
    required this.onToggleStatus,
    required this.onEdit,
    required this.onDelete,
  });

  final TransactionModel transaction;
  final MatrixViewModel viewModel;
  final VoidCallback onToggleStatus;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isProjected = transaction.isProjected;
    final isOverdue =
        isProjected &&
        WeekCalculator.compareDates(transaction.date, viewModel.today) < 0;

    final sourceName =
        viewModel.accountsById[transaction.accountId]?.name ?? 'Cuenta';
    final destName = transaction.destinationAccountId == null
        ? null
        : viewModel.accountsById[transaction.destinationAccountId!]?.name;

    final accountLabel = destName != null
        ? '$sourceName → $destName'
        : sourceName;

    final amountColor = switch (transaction.type) {
      TransactionType.income => const Color(0xFF1B8A5A),
      TransactionType.expense => const Color(0xFFC62828),
      TransactionType.transfer => theme.colorScheme.secondary,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('tx_toggle_${transaction.id}'),
            onPressed: onToggleStatus,
            icon: Icon(
              isProjected
                  ? Icons.radio_button_unchecked
                  : Icons.check_circle,
              color: isProjected
                  ? theme.colorScheme.outline
                  : const Color(0xFF1B8A5A),
              size: 22,
            ),
            tooltip: isProjected
                ? 'Marcar como realizado'
                : 'Marcar como proyectado',
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        transaction.description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontStyle: isProjected
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
                      ),
                    ),
                    if (transaction.isRecurringInstance) ...<Widget>[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Movimiento recurrente',
                        child: Icon(
                          Icons.repeat,
                          size: 15,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      WeekCalculator.formatShortDate(transaction.date),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '· $accountLabel',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    _StatusChip(
                      isProjected: isProjected,
                      isOverdue: isOverdue,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                Money.format(transaction.amountCents),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontStyle: isProjected ? FontStyle.italic : FontStyle.normal,
                  color: amountColor,
                  fontFeatures: AppTheme.tabularNumbers,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    key: ValueKey<String>('tx_edit_${transaction.id}'),
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Editar',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                  IconButton(
                    key: ValueKey<String>('tx_delete_${transaction.id}'),
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    tooltip: 'Eliminar',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.isProjected, required this.isOverdue});

  final bool isProjected;
  final bool isOverdue;

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color fgColor;
    final String label;

    if (isOverdue) {
      bgColor = const Color(0xFFFFF3E0);
      fgColor = const Color(0xFFE65100);
      label = 'Pendiente de confirmar';
    } else if (isProjected) {
      bgColor = const Color(0xFFE8EEF5);
      fgColor = const Color(0xFF455A64);
      label = 'Proyectado';
    } else {
      bgColor = const Color(0xFFE8F5E9);
      fgColor = const Color(0xFF1B8A5A);
      label = 'Realizado';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fgColor,
        ),
      ),
    );
  }
}
