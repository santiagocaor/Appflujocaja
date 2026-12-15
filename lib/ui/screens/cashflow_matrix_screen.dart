import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/money.dart';
import '../../core/utils/week_calculator.dart';
import '../../providers/cashflow_providers.dart';
import '../../providers/dashboard_providers.dart';
import '../widgets/cashflow_matrix_table.dart';
import '../widgets/quick_transaction_form.dart';
import 'categories_screen.dart';
import 'dashboard_screen.dart';
import 'settings_screen.dart';

class CashflowMatrixScreen extends ConsumerWidget {
  const CashflowMatrixScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMonth = ref.watch(selectedMatrixMonthProvider);
    final matrixAsync = ref.watch(matrixViewModelProvider);
    final alertCount = ref.watch(
      dashboardViewModelProvider.select(
        (async) => async.valueOrNull?.criticalAlertCount ?? 0,
      ),
    );
    final today = ref.watch(todayProvider);
    final todayMonth = WeekCalculator.matrixMonthForDate(today);
    final isCurrentMonth =
        selectedMonth.year == todayMonth.year &&
        selectedMonth.month == todayMonth.month;

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Text(
          'Flujo de Caja Semanal',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: <Widget>[
          if (!isCurrentMonth)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(selectedMatrixMonthProvider.notifier).goToToday(),
                icon: const Icon(Icons.today, size: 18),
                label: const Text('Hoy'),
              ),
            ),
          IconButton(
            key: const ValueKey<String>('open_dashboard_button'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DashboardScreen(),
                ),
              );
            },
            icon: Badge.count(
              isLabelVisible: alertCount > 0,
              count: alertCount,
              child: const Icon(Icons.insights_outlined),
            ),
            tooltip: 'Dashboard y alertas',
          ),
          IconButton(
            key: const ValueKey<String>('open_categories_button'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CategoriesScreen(),
                ),
              );
            },
            icon: const Icon(Icons.account_tree_outlined),
            tooltip: 'Macro-categorías y conceptos',
          ),
          IconButton(
            key: const ValueKey<String>('open_settings_button'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Configuración',
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: matrixAsync.maybeWhen(
        data: (vm) => FloatingActionButton.extended(
          onPressed: () => showQuickTransactionForm(
            context: context,
            viewModel: vm,
          ),
          icon: const Icon(Icons.add),
          label: const Text('Movimiento'),
        ),
        orElse: () => null,
      ),
      body: matrixAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Error cargando flujo de caja: $err',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ),
        data: (vm) => Column(
          children: <Widget>[
            _MonthSelectorHeader(
              viewModel: vm,
              onPrevious: () => ref
                  .read(selectedMatrixMonthProvider.notifier)
                  .previousMonth(),
              onNext: () =>
                  ref.read(selectedMatrixMonthProvider.notifier).nextMonth(),
            ),
            const Divider(height: 1),
            Expanded(child: CashflowMatrixTable(viewModel: vm)),
            _LegendFooter(startDate: vm.settings.startDate),
          ],
        ),
      ),
    );
  }
}

class _MonthSelectorHeader extends StatelessWidget {
  const _MonthSelectorHeader({
    required this.viewModel,
    required this.onPrevious,
    required this.onNext,
  });

  final MatrixViewModel viewModel;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    final monthNavigation = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton.filledTonal(
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Mes anterior',
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 160),
          child: Text(
            viewModel.month.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        IconButton.filledTonal(
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Mes siguiente',
          visualDensity: VisualDensity.compact,
        ),
      ],
    );

    final kpiChips = Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: isWide ? WrapAlignment.end : WrapAlignment.center,
      children: <Widget>[
        _KpiPill(
          label: 'Saldo Real Hoy',
          value: Money.format(viewModel.realBalanceTodayCents),
          valueColor: viewModel.realBalanceTodayCents < 0
              ? const Color(0xFFB71C1C)
              : const Color(0xFF1B8A5A),
        ),
        _KpiPill(
          label: 'Proyectado Fin de Mes',
          value: Money.format(viewModel.projectedEndOfMonthCents),
          valueColor:
              viewModel.projectedEndOfMonthCents <
                  viewModel.settings.lowBalanceThresholdCents
              ? const Color(0xFFB71C1C)
              : theme.colorScheme.primary,
        ),
      ],
    );

    return Container(
      width: double.infinity,
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: <Widget>[monthNavigation, kpiChips],
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '$label: ',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendFooter extends StatelessWidget {
  const _LegendFooter({required this.startDate});

  final DateTime startDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'Cursiva = incluye proyectados',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          Text(
            'Inicio: ${WeekCalculator.formatShortDate(startDate)} (Lunes)',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            'Toca una celda para ver detalle o agregar',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
